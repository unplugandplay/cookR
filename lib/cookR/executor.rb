# frozen_string_literal: true

require 'open3'

module CookR
  class Executor
    DEFAULT_REVIEW_PROMPT = <<~PROMPT
      Review the work done in the previous step.
      Check the session log for what changed.
      Identify issues categorized as High, Medium, or Low severity.
    PROMPT

    DEFAULT_GATE_PROMPT = <<~PROMPT
      Based on the review, respond with exactly DONE or ITERATE
      on its own line, followed by a brief reason.

      DONE if: the work is complete and no High severity issues remain.
      ITERATE if: there are High severity issues or the work is incomplete.
    PROMPT

    NEXT_KEYWORDS = %w[NEXT CONTINUE].freeze
    RALPH_DONE_KEYWORDS = %w[DONE COMPLETE FINISHED].freeze

    def initialize(cleanup_handlers)
      @cleanup_handlers = cleanup_handlers
    end

    def execute(node, ctx)
      case node[:type]
      when :work
        execute_work(node, ctx)
      when :repeat
        execute_repeat(node, ctx)
      when :review
        execute_review(node, ctx)
      when :ralph
        execute_ralph(node, ctx)
      when :composition
        execute_composition(node, ctx)
      else
        raise CookRError, "Unknown node type: #{node[:type]}"
      end
    end

    private

    def execute_work(node, ctx)
      pool = Race.create_runner_pool(ctx[:project_root], ctx[:config], ctx[:run_agents])
      register_cleanup { pool.stop_all }

      Logger.log_step("Work step with #{ctx[:step_config][:work][:agent]}:#{ctx[:step_config][:work][:model]}")

      log_file = Logger.create_session_log(ctx[:project_root])

      prompt = Template.render_template(ctx[:cook_md], {
        step: 'work',
        prompt: node[:prompt],
        last_message: ctx[:last_message],
        iteration: 1,
        max_iterations: 1,
        log_file: log_file,
        ralph_iteration: ctx[:ralph_iteration],
        max_ralph: ctx[:max_ralph],
        repeat_pass: ctx[:repeat_pass],
        max_repeat_passes: ctx[:max_repeat_passes]
      })

      puts "  Prompt: #{prompt[0..100]}..." if ctx[:show_request]

      runner = pool.get(ctx[:step_config][:work][:sandbox])
      output = runner.run_agent(
        ctx[:step_config][:work][:agent],
        ctx[:step_config][:work][:model],
        prompt
      ) { |line| puts "  #{line}" }

      begin
        Logger.append_to_log(log_file, 'work', 1, output)
      rescue
        # ok
      end

      { last_message: output, log_file: log_file }
    end

    def execute_repeat(node, ctx)
      result = { last_message: ctx[:last_message] }

      node[:count].times do |pass|
        Logger.log_step("Repeat pass #{pass + 1}/#{node[:count]}")
        result = execute(node[:inner], ctx.merge(
          last_message: result[:last_message],
          repeat_pass: pass + 1,
          max_repeat_passes: node[:count]
        ))
      end

      result
    end

    def execute_review(node, ctx)
      pool = Race.create_runner_pool(ctx[:project_root], ctx[:config], ctx[:run_agents])
      register_cleanup { pool.stop_all }

      # Handle compound inner nodes
      if node[:inner][:type] != :work
        inner_result = execute(node[:inner], ctx)
        iterate_prompt = node[:iterate_prompt] || 'Continue working on the task based on the review feedback.'

        loop_config = {
          work_prompt: iterate_prompt,
          review_prompt: node[:review_prompt] || DEFAULT_REVIEW_PROMPT,
          gate_prompt: node[:gate_prompt] || DEFAULT_GATE_PROMPT,
          iterate_prompt: node[:iterate_prompt],
          steps: ctx[:step_config],
          max_iterations: node[:max_iterations],
          project_root: ctx[:project_root],
          initial_last_message: inner_result[:last_message],
          skip_first_work: true,
          ralph_iteration: ctx[:ralph_iteration],
          max_ralph: ctx[:max_ralph],
          repeat_pass: ctx[:repeat_pass],
          max_repeat_passes: ctx[:max_repeat_passes]
        }

        loop_result = AgentLoop.agent_loop(pool, loop_config, ctx[:cook_md])

        return {
          last_message: loop_result[:last_message],
          log_file: loop_result[:log_file],
          verdict: loop_result[:verdict],
          iterations: loop_result[:iterations]
        }
      end

      # Simple case: inner is a Work node
      loop_config = {
        work_prompt: node[:inner][:prompt],
        review_prompt: node[:review_prompt] || DEFAULT_REVIEW_PROMPT,
        gate_prompt: node[:gate_prompt] || DEFAULT_GATE_PROMPT,
        iterate_prompt: node[:iterate_prompt],
        steps: ctx[:step_config],
        max_iterations: node[:max_iterations],
        project_root: ctx[:project_root],
        ralph_iteration: ctx[:ralph_iteration],
        max_ralph: ctx[:max_ralph],
        repeat_pass: ctx[:repeat_pass],
        max_repeat_passes: ctx[:max_repeat_passes]
      }

      loop_result = AgentLoop.agent_loop(pool, loop_config, ctx[:cook_md])

      {
        last_message: loop_result[:last_message],
        log_file: loop_result[:log_file],
        verdict: loop_result[:verdict],
        iterations: loop_result[:iterations]
      }
    end

    def execute_ralph(node, ctx)
      result = { last_message: ctx[:last_message] }

      ralph_step_config = ctx[:step_config][:ralph][:agent] ? ctx[:step_config][:ralph] : ctx[:step_config][:gate]

      pool = Race.create_runner_pool(ctx[:project_root], ctx[:config], ctx[:run_agents])
      register_cleanup { pool.stop_all }

      node[:max_tasks].times do |task|
        task_num = task + 1
        Logger.log_phase("Ralph task #{task_num}/#{node[:max_tasks]}")

        result = execute(node[:inner], ctx.merge(
          last_message: result[:last_message],
          ralph_iteration: task_num,
          max_ralph: node[:max_tasks]
        ))

        if result[:verdict] == 'MAX_ITERATIONS'
          Logger.log_warn("Ralph: inner loop hit max iterations on task #{task_num} — stopping (not converging)")
          return result
        end

        Logger.log_step('Ralph gate...')

        prompt = Template.render_template(ctx[:cook_md], {
          step: 'ralph',
          prompt: node[:gate_prompt],
          last_message: result[:last_message],
          iteration: task_num,
          max_iterations: node[:max_tasks],
          log_file: result[:log_file] || '',
          ralph_iteration: task_num,
          max_ralph: node[:max_tasks],
          repeat_pass: ctx[:repeat_pass],
          max_repeat_passes: ctx[:max_repeat_passes]
        })

        runner = pool.get(ralph_step_config[:sandbox])
        output = runner.run_agent(ralph_step_config[:agent], ralph_step_config[:model], prompt) { |line| puts "  #{line}" }

        verdict = parse_ralph_verdict(output)
        if verdict == 'DONE'
          Logger.log_ok("Ralph: DONE after #{task_num} tasks")
          return result.merge(last_message: output)
        end
        Logger.log_step("Ralph: NEXT — continuing to task #{task_num + 1}")
      end

      Logger.log_warn("Ralph: max tasks (#{node[:max_tasks]}) reached — stopping")
      result
    end

    def execute_composition(node, ctx)
      project_root = ctx[:project_root]

      # Verify git repo
      begin
        `git -C "#{project_root}" rev-parse --is-inside-work-tree 2>/dev/null`
        raise CookRError, 'Not a git repository' unless $?.success?
      rescue
        Logger.log_err('Composition requires a git repository (for worktree isolation)')
        raise CookRError, 'Composition requires a git repository'
      end

      # Ensure HEAD exists
      begin
        `git -C "#{project_root}" rev-parse HEAD 2>/dev/null`
        unless $?.success?
          Logger.log_step('No commits yet — creating initial empty commit')
          `git -C "#{project_root}" commit --allow-empty -m "initial (cookR)" 2>/dev/null`
        end
      rescue
        # continue
      end

      # Check for uncommitted changes
      begin
        `git -C "#{project_root}" diff --quiet 2>/dev/null`
        `git -C "#{project_root}" diff --cached --quiet 2>/dev/null`
      rescue
        raise CookRError, 'Cannot run composition command: working tree has uncommitted changes. Please commit or stash your changes first.'
      end

      session = Race.session_id
      n = node[:branches].length

      Logger.log_phase("Composition — #{n} branches, resolver: #{node[:resolver]}")
      Logger.log_step("Session: #{session}")

      base_commit = `git -C "#{project_root}" rev-parse HEAD`.strip

      # Create worktrees
      worktrees = []
      begin
        n.times do |i|
          wt_path = File.join(project_root, '.cook', 'race', session, "run-#{i + 1}")
          branch = "cook-#{session}-#{i + 1}"
          wt = Race.create_worktree(project_root, wt_path, branch)
          worktrees << wt
          Logger.log_ok("Worktree run-#{i + 1}: #{wt[:branch_name]}")
        end
      rescue => err
        worktrees.each do |wt|
          begin
            Race.remove_worktree(project_root, wt[:worktree_path], wt[:branch_name])
          rescue
            # best effort
          end
        end
        Race.cleanup_session_dir(project_root, session)
        raise err
      end

      # Execute branches in parallel
      pools = worktrees.map { |wt| Race.create_runner_pool(wt[:worktree_path], ctx[:config], ctx[:run_agents]) }
      cook_mds = worktrees.map { |wt| Template.load_cook_md(wt[:worktree_path]) }

      register_cleanup do
        pools.each(&:stop_all)
        worktrees.each do |wt|
          begin
            Race.remove_worktree(project_root, wt[:worktree_path], wt[:branch_name])
          rescue
            # best effort
          end
        end
        Race.cleanup_session_dir(project_root, session)
      end

      # Run branches
      promises = worktrees.map.with_index do |wt, i|
        branch_node = node[:branches][i]
        branch_ctx = ctx.merge(
          project_root: wt[:worktree_path],
          cook_md: cook_mds[i]
        )
        execute_branch_for_composition(branch_node, branch_ctx, pools[i])
      end

      settled = promises.map do |promise|
        begin
          { status: :fulfilled, value: promise }
        rescue => err
          { status: :rejected, reason: err }
        end
      end

      # Stop all pools
      pools.each(&:stop_all)

      # Commit changes in each worktree
      worktrees.each_with_index do |wt, i|
        begin
          `git -C "#{wt[:worktree_path]}" add -A 2>/dev/null`
          status = `git -C "#{wt[:worktree_path]}" status --porcelain 2>/dev/null`.strip
          if status && !status.empty?
            `git -C "#{wt[:worktree_path]}" commit -m "cook run #{i + 1}" 2>/dev/null`
          end
        rescue => err
          Logger.log_warn("Run #{i + 1} commit failed: #{err}")
        end
      end

      # Build results
      results = settled.map.with_index do |result, i|
        {
          index: i + 1,
          status: result[:status] == :fulfilled ? :done : :error,
          log_file: result[:status] == :fulfilled ? result[:value][:log_file] : '',
          worktree_path: worktrees[i][:worktree_path],
          branch_name: worktrees[i][:branch_name],
          error: result[:status] == :rejected ? result[:reason].to_s : nil
        }
      end

      # Print summary
      puts ''
      Logger.log_phase('Results')
      results.each do |r|
        if r[:status] == :done
          Logger.log_ok("Run #{r[:index]}: done (#{r[:branch_name]})")
        else
          Logger.log_err("Run #{r[:index]}: error — #{r[:error]}")
        end
        Logger.log_step("  Log: #{r[:log_file]}") if r[:log_file] && !r[:log_file].empty?
      end

      successful_runs = results.select { |r| r[:status] == :done }
      if successful_runs.empty?
        Logger.log_err('All runs failed.')
        cleanup_worktrees(project_root, results, session)
        return { last_message: '' }
      end

      # Dispatch to resolver
      case node[:resolver]
      when :pick
        resolve_pick(results, successful_runs, node[:criteria], project_root, ctx, session)
      when :merge
        resolve_merge(results, successful_runs, node[:criteria] || 'Combine the best elements.', project_root, ctx, session, base_commit)
      when :compare
        resolve_compare(results, successful_runs, project_root, ctx, session, base_commit)
      end
    end

    def execute_branch_for_composition(node, ctx, pool)
      case node[:type]
      when :work
        log_file = Logger.create_session_log(ctx[:project_root])

        prompt = Template.render_template(ctx[:cook_md], {
          step: 'work',
          prompt: node[:prompt],
          last_message: ctx[:last_message],
          iteration: 1,
          max_iterations: 1,
          log_file: log_file,
          ralph_iteration: ctx[:ralph_iteration],
          max_ralph: ctx[:max_ralph],
          repeat_pass: ctx[:repeat_pass],
          max_repeat_passes: ctx[:max_repeat_passes]
        })

        runner = pool.get(ctx[:step_config][:work][:sandbox])
        output = runner.run_agent(ctx[:step_config][:work][:agent], ctx[:step_config][:work][:model], prompt) { |line| puts "  #{line}" }

        begin
          Logger.append_to_log(log_file, 'work', 1, output)
        rescue
          # ok
        end

        { last_message: output, log_file: log_file }

      when :review
        work_prompt = if node[:inner][:type] == :work
                       node[:inner][:prompt]
                     else
                       inner_result = execute_branch_for_composition(node[:inner], ctx, pool)
                       ctx = ctx.merge(last_message: inner_result[:last_message])
                       node[:iterate_prompt] || 'Continue working on the task based on the review feedback.'
                     end

        loop_config = {
          work_prompt: work_prompt,
          review_prompt: node[:review_prompt] || DEFAULT_REVIEW_PROMPT,
          gate_prompt: node[:gate_prompt] || DEFAULT_GATE_PROMPT,
          iterate_prompt: node[:iterate_prompt],
          steps: ctx[:step_config],
          max_iterations: node[:max_iterations],
          project_root: ctx[:project_root],
          initial_last_message: ctx[:last_message],
          skip_first_work: node[:inner][:type] != :work,
          ralph_iteration: ctx[:ralph_iteration],
          max_ralph: ctx[:max_ralph],
          repeat_pass: ctx[:repeat_pass],
          max_repeat_passes: ctx[:max_repeat_passes]
        }

        loop_result = AgentLoop.agent_loop(pool, loop_config, ctx[:cook_md])
        {
          last_message: loop_result[:last_message],
          log_file: loop_result[:log_file],
          verdict: loop_result[:verdict],
          iterations: loop_result[:iterations]
        }

      when :repeat
        result = { last_message: ctx[:last_message] }
        node[:count].times do |pass|
          result = execute_branch_for_composition(node[:inner], ctx.merge(
            last_message: result[:last_message],
            repeat_pass: pass + 1,
            max_repeat_passes: node[:count]
          ), pool)
        end
        result

      when :ralph
        result = { last_message: ctx[:last_message] }
        node[:max_tasks].times do |task|
          task_num = task + 1
          result = execute_branch_for_composition(node[:inner], ctx.merge(
            last_message: result[:last_message],
            ralph_iteration: task_num,
            max_ralph: node[:max_tasks]
          ), pool)

          if result[:verdict] == 'MAX_ITERATIONS'
            Logger.log_warn("Ralph: inner loop hit max iterations on task #{task_num} — stopping (not converging)")
            return result
          end

          ralph_step_config = ctx[:step_config][:ralph][:agent] ? ctx[:step_config][:ralph] : ctx[:step_config][:gate]
          prompt = Template.render_template(ctx[:cook_md], {
            step: 'ralph',
            prompt: node[:gate_prompt],
            last_message: result[:last_message],
            iteration: task_num,
            max_iterations: node[:max_tasks],
            log_file: result[:log_file] || '',
            ralph_iteration: task_num,
            max_ralph: node[:max_tasks],
            repeat_pass: ctx[:repeat_pass],
            max_repeat_passes: ctx[:max_repeat_passes]
          })

          runner = pool.get(ralph_step_config[:sandbox])
          output = runner.run_agent(ralph_step_config[:agent], ralph_step_config[:model], prompt) { |line| puts "  #{line}" }

          verdict = parse_ralph_verdict(output)
          return result.merge(last_message: output) if verdict == 'DONE'
        end
        result

      when :composition
        # Nested composition
        execute(node, ctx)
      end
    end

    def resolve_pick(results, successful_runs, criteria, project_root, ctx, session)
      if successful_runs.length == 1
        Logger.log_ok("Only Run #{successful_runs[0][:index]} succeeded — auto-selecting.")
        apply_and_cleanup(project_root, results, successful_runs[0][:index], session)
        return { last_message: "Run #{successful_runs[0][:index]} selected" }
      end

      Logger.log_phase('Picking best run')
      Logger.log_step('Spawning pick agent to compare results...')

      judge_prompt = Race.build_judge_prompt(results, criteria)
      gate_step = ctx[:step_config][:gate]
      pool = Race.create_runner_pool(project_root, ctx[:config], ctx[:run_agents])

      begin
        runner = pool.get(gate_step[:sandbox])
        judge_output = runner.run_agent(gate_step[:agent], gate_step[:model], judge_prompt) { |line| puts "  #{line}" }
      rescue => err
        Logger.log_err("Pick failed: #{err}")
        Logger.log_warn('You can manually compare branches and merge the winner.')
        results.each { |r| Logger.log_step("  Run #{r[:index]}: git diff HEAD...#{r[:branch_name]}") }
        pool.stop_all
        cleanup_worktrees(project_root, results, session)
        return { last_message: '' }
      end

      pool.stop_all

      winner = Race.parse_judge_verdict(judge_output, results.length)
      if winner.nil?
        Logger.log_warn('Pick did not return a clear verdict. You can manually compare:')
        successful_runs.each { |r| Logger.log_step("  Run #{r[:index]}: git diff HEAD...#{r[:branch_name]}") }
        cleanup_worktrees(project_root, results, session)
        return { last_message: '' }
      end

      Logger.log_ok("Picked Run #{winner}")
      apply_and_cleanup(project_root, results, winner, session)
      { last_message: "Run #{winner} selected" }
    end

    def resolve_merge(results, successful_runs, criteria, project_root, ctx, session, base_commit)
      if successful_runs.length == 1
        Logger.log_ok("Only Run #{successful_runs[0][:index]} succeeded — using as merge result.")
        apply_and_cleanup(project_root, results, successful_runs[0][:index], session)
        return { last_message: "Run #{successful_runs[0][:index]} selected" }
      end

      Logger.log_phase('Merging runs')
      Logger.log_step('Creating merge worktree...')

      merge_wt_path = File.join(project_root, '.cook', 'race', session, 'merge')
      merge_branch = "cook-#{session}-merge"
      merge_wt = Race.create_worktree(project_root, merge_wt_path, merge_branch)
      Logger.log_ok("Merge worktree: #{merge_wt[:branch_name]}")

      # Collect diffs and logs
      context_parts = successful_runs.map do |r|
        diff = `git -C "#{r[:worktree_path]}" diff #{base_commit}..HEAD 2>/dev/null`.strip
        log = File.exist?(r[:log_file]) ? File.read(r[:log_file]) : '(no log)'
        "--- Run #{r[:index]} Diff ---\n#{diff.empty? ? '(no changes)' : diff}\n\n--- Run #{r[:index]} Log ---\n#{log}"
      end

      # Write MERGE_CONTEXT.md
      merge_context_content = <<~CONTENT
        # Merge Context

        Synthesize the best parts of multiple parallel runs.

        ## Criteria
        #{criteria}

        ## Run Results

        #{context_parts.join("\n\n")}
      CONTENT
      File.write(File.join(merge_wt[:worktree_path], 'MERGE_CONTEXT.md'), merge_context_content)

      merge_work_prompt = "Synthesize the best parts of the provided runs. Read MERGE_CONTEXT.md for the run diffs and logs.\n\nCriteria: #{criteria}\n\nCombine the strongest elements from each run into a single coherent implementation."

      merge_pool = Race.create_runner_pool(merge_wt[:worktree_path], ctx[:config], ctx[:run_agents])

      merge_loop_config = {
        work_prompt: merge_work_prompt,
        review_prompt: DEFAULT_REVIEW_PROMPT,
        gate_prompt: DEFAULT_GATE_PROMPT,
        steps: ctx[:step_config],
        max_iterations: 3,
        project_root: merge_wt[:worktree_path],
        ralph_iteration: ctx[:ralph_iteration],
        max_ralph: ctx[:max_ralph],
        repeat_pass: ctx[:repeat_pass],
        max_repeat_passes: ctx[:max_repeat_passes]
      }

      begin
        merge_result = AgentLoop.agent_loop(merge_pool, merge_loop_config, ctx[:cook_md])
      rescue => err
        Logger.log_err("Merge loop failed: #{err}")
        merge_pool.stop_all
        results.each { |r| Race.remove_worktree(project_root, r[:worktree_path], r[:branch_name]) rescue nil }
        Race.remove_worktree(project_root, merge_wt[:worktree_path], merge_branch) rescue nil
        Race.cleanup_session_dir(project_root, session)
        return { last_message: '' }
      end

      merge_pool.stop_all

      # Remove MERGE_CONTEXT.md
      begin
        File.delete(File.join(merge_wt[:worktree_path], 'MERGE_CONTEXT.md'))
      rescue
        # ok
      end

      # Commit merge result
      begin
        `git -C "#{merge_wt[:worktree_path]}" add -A 2>/dev/null`
        status = `git -C "#{merge_wt[:worktree_path]}" status --porcelain 2>/dev/null`.strip
        if status && !status.empty?
          `git -C "#{merge_wt[:worktree_path]}" commit -m "cook merge" 2>/dev/null`
        end
      rescue => err
        Logger.log_warn("Merge commit failed: #{err}")
      end

      # Apply merge result to main branch
      begin
        `git -C "#{project_root}" merge "#{merge_branch}" --no-edit 2>/dev/null`
        if $?.success?
          Logger.log_ok("Merged #{merge_branch} into current branch")
        else
          raise "merge failed"
        end
      rescue => err
        Logger.log_warn("Merge failed: #{err}")
        Logger.log_step("  cd #{project_root} && git status")
        Logger.log_step("  Merge branch preserved: #{merge_branch}")
        results.each { |r| Logger.log_step("  Run #{r[:index]}: #{r[:branch_name]}") }
        return { last_message: merge_result[:last_message], log_file: merge_result[:log_file] }
      end

      # Cleanup
      results.each { |r| Race.remove_worktree(project_root, r[:worktree_path], r[:branch_name]) }
      Race.remove_worktree(project_root, merge_wt[:worktree_path], merge_branch)
      Race.cleanup_session_dir(project_root, session)
      Logger.log_ok('Cleaned up worktrees')

      { last_message: merge_result[:last_message], log_file: merge_result[:log_file] }
    end

    def resolve_compare(results, successful_runs, project_root, ctx, session, base_commit)
      Logger.log_phase('Comparing runs')
      Logger.log_step('Spawning agent to build comparison...')

      context_parts = successful_runs.map do |r|
        diff = `git -C "#{r[:worktree_path]}" diff #{base_commit}..HEAD 2>/dev/null`.strip
        log = File.exist?(r[:log_file]) ? File.read(r[:log_file]) : '(no log)'
        "--- Run #{r[:index]} Diff ---\n#{diff.empty? ? '(no changes)' : diff}\n\n--- Run #{r[:index]} Log ---\n#{log}"
      end

      compare_prompt = <<~PROMPT
        You are comparing multiple parallel implementations.
        Review the run diffs and logs below and produce a structured comparison document in Markdown.

        For each run, summarize:
        - What approach was taken
        - Key strengths
        - Key weaknesses
        - Notable implementation details

        Then provide an overall recommendation with reasoning.

        #{context_parts.join("\n\n")}
      PROMPT

      gate_step = ctx[:step_config][:gate]
      pool = Race.create_runner_pool(project_root, ctx[:config], ctx[:run_agents])

      begin
        runner = pool.get(gate_step[:sandbox])
        compare_output = runner.run_agent(gate_step[:agent], gate_step[:model], compare_prompt) { |line| puts "  #{line}" }
      rescue => err
        Logger.log_err("Compare failed: #{err}")
        pool.stop_all
        results.each { |r| Race.remove_worktree(project_root, r[:worktree_path], r[:branch_name]) rescue nil }
        Race.cleanup_session_dir(project_root, session)
        return { last_message: '' }
      end

      pool.stop_all

      # Write comparison doc
      compare_dir = File.join(project_root, '.cook')
      FileUtils.mkdir_p(compare_dir)
      compare_path = File.join(compare_dir, "compare-#{session}.md")
      File.write(compare_path, compare_output)
      Logger.log_ok("Comparison written to #{compare_path}")

      # Print branch info
      Logger.log_step('Run worktrees preserved for inspection:')
      successful_runs.each { |r| Logger.log_step("  Run #{r[:index]}: #{r[:worktree_path]}") }

      { last_message: compare_output }
    end

    def apply_and_cleanup(project_root, results, winner, session)
      winner_result = results.find { |r| r[:index] == winner }

      print "\n  Apply Run #{winner} to current branch? [Y/n] "
      answer = $stdin.gets
      should_apply = !answer || answer.strip.downcase != 'n'

      if should_apply
        begin
          `git -C "#{project_root}" merge "#{winner_result[:branch_name]}" --no-edit 2>/dev/null`
          if $?.success?
            Logger.log_ok("Merged #{winner_result[:branch_name]} into current branch")
          else
            raise "merge failed"
          end
        rescue => err
          Logger.log_warn("Merge failed: #{err}")
          Logger.log_step("  cd #{project_root} && git status")
          results.each { |r| Logger.log_step("  Run #{r[:index]}: #{r[:branch_name]} @ #{r[:worktree_path]}") }
          return
        end
        cleanup_worktrees(project_root, results, session)
      else
        Logger.log_step("Skipped merge. Winner branch: #{winner_result[:branch_name]}")
        Logger.log_step("  To apply later: git merge #{winner_result[:branch_name]}")
      end
    end

    def cleanup_worktrees(project_root, results, session)
      print "  Remove worktrees and branches? [Y/n] "
      answer = $stdin.gets
      should_clean = !answer || answer.strip.downcase != 'n'

      if should_clean
        results.each { |r| Race.remove_worktree(project_root, r[:worktree_path], r[:branch_name]) }
        Race.cleanup_session_dir(project_root, session)
        Logger.log_ok('Cleaned up worktrees and branches')
      else
        Logger.log_step('Worktrees preserved.')
      end
    end

    def parse_ralph_verdict(output)
      output.each_line do |line|
        upper = line.strip.upcase
        return 'DONE' if RALPH_DONE_KEYWORDS.any? { |kw| upper.include?(kw) }
        return 'NEXT' if NEXT_KEYWORDS.any? { |kw| upper.include?(kw) }
      end
      Logger.log_warn('Ralph gate: no NEXT/DONE verdict found in output — defaulting to DONE (fail-safe)')
      'DONE'
    end

    def register_cleanup(&block)
      @cleanup_handlers << block
    end
  end
end

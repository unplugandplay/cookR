# frozen_string_literal: true

require 'fileutils'

module CookR
  class Race
    JUDGE_PROMPT = <<~PROMPT
      You are judging multiple parallel implementations of the same task.
      Read the session logs below and select the best run.
      Consider: correctness, completeness, code quality, and whether the gate passed.

      Respond with PICK <N> on its own line (e.g. PICK 2), followed by a brief explanation of why this run is the best.
    PROMPT

    def self.session_id
      d = Time.now
      rand = Random.rand(36**4).to_s(36).rjust(4, '0')
      "#{d.year}#{format('%02d', d.month)}#{format('%02d', d.day)}-#{format('%02d', d.hour)}#{format('%02d', d.min)}#{format('%02d', d.sec)}-#{rand}"
    end

    def self.create_worktree(project_root, worktree_path, branch_name)
      `git -C "#{project_root}" worktree add "#{worktree_path}" -b "#{branch_name}" HEAD 2>/dev/null`

      # Copy config files that may be gitignored
      files_to_copy = ['.cook/config.json', '.cook/docker.json', 'COOK.md']
      files_to_copy.each do |file|
        src = File.join(project_root, file)
        dst = File.join(worktree_path, file)
        if File.exist?(src)
          FileUtils.mkdir_p(File.dirname(dst))
          FileUtils.cp(src, dst)
        end
      end

      { worktree_path: worktree_path, branch_name: branch_name }
    end

    def self.remove_worktree(project_root, worktree_path, branch_name)
      `git -C "#{project_root}" worktree remove "#{worktree_path}" --force 2>/dev/null`
      `git -C "#{project_root}" branch -D "#{branch_name}" 2>/dev/null`
    end

    def self.cleanup_session_dir(project_root, session)
      session_dir = File.join(project_root, '.cook', 'race', session)
      FileUtils.rm_rf(session_dir)
    end

    def self.create_runner_pool(worktree_path, config, run_agents)
      RunnerPool.new do |mode|
        case mode
        when 'agent'
          NativeRunner.new(worktree_path, config[:env])
        when 'docker'
          raise CookRError, 'Docker sandbox not yet implemented in Ruby version'
        else
          raise CookRError, "Unknown sandbox mode: #{mode}"
        end
      end
    end

    def self.build_judge_prompt(results, custom_criteria = nil)
      logs = results
             .select { |r| r[:status] == :done }
             .map do |r|
               log = File.exist?(r[:log_file]) ? File.read(r[:log_file]) : '(no log)'
               "--- Run #{r[:index]} Log ---\n#{log}"
             end
             .join("\n\n")

      preamble = custom_criteria ? "#{JUDGE_PROMPT}\n\nAdditional criteria: #{custom_criteria}" : JUDGE_PROMPT
      "#{preamble}\n\n#{logs}"
    end

    def self.parse_judge_verdict(output, max_run)
      output.each_line do |line|
        match = line.strip.match(/^PICK\s+(\d+)/i)
        if match
          n = match[1].to_i
          return n if n >= 1 && n <= max_run
        end
      end
      nil
    end
  end
end

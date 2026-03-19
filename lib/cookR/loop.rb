# frozen_string_literal: true

module CookR
  class AgentLoop
    DONE_KEYWORDS = %w[DONE PASS COMPLETE APPROVE ACCEPT].freeze
    ITERATE_KEYWORDS = %w[ITERATE REVISE RETRY].freeze

    def self.agent_loop(pool, config, cook_md)
      log_file = Logger.create_session_log(config[:project_root])
      last_message = config[:initial_last_message] || ''

      (1..config[:max_iterations]).each do |i|
        work_step_name = (i > 1 && config[:iterate_prompt]) ? :iterate : :work
        work_prompt = (i > 1 && config[:iterate_prompt]) ? config[:iterate_prompt] : config[:work_prompt]

        steps = if i == 1 && config[:skip_first_work]
                  [
                    { name: :review, prompt: config[:review_prompt] },
                    { name: :gate, prompt: config[:gate_prompt] }
                  ]
                else
                  [
                    { name: work_step_name, prompt: work_prompt },
                    { name: :review, prompt: config[:review_prompt] },
                    { name: :gate, prompt: config[:gate_prompt] }
                  ]
                end

        steps.each do |step|
          step_config = config[:steps][step[:name]]

          puts "  [#{step[:name].to_s.upcase}] Iteration #{i}/#{config[:max_iterations]}"

          ctx = {
            step: step[:name].to_s,
            prompt: step[:prompt],
            last_message: last_message,
            iteration: i,
            max_iterations: config[:max_iterations],
            log_file: log_file,
            ralph_iteration: config[:ralph_iteration],
            max_ralph: config[:max_ralph],
            repeat_pass: config[:repeat_pass],
            max_repeat_passes: config[:max_repeat_passes]
          }

          prompt = Template.render_template(cook_md, ctx)

          begin
            runner = pool.get(step_config[:sandbox])
            output = runner.run_agent(step_config[:agent], step_config[:model], prompt) { |line| puts "    #{line}" }
          rescue => err
            puts "  Warning: #{step[:name]} step failed (iteration #{i}): #{err}"
            return { verdict: 'ITERATE', iterations: i, last_message: last_message, log_file: log_file }
          end

          last_message = output
          begin
            Logger.append_to_log(log_file, step[:name].to_s, i, output)
          rescue => err
            puts "Warning: failed to write session log: #{err}"
          end
        end

        verdict = parse_gate_verdict(last_message)
        if verdict == 'DONE'
          Logger.log_ok('Gate: DONE — loop complete')
          return { verdict: 'DONE', iterations: i, last_message: last_message, log_file: log_file }
        end
        if i < config[:max_iterations]
          Logger.log_warn("Gate: ITERATE — continuing to iteration #{i + 1}")
        end
      end

      Logger.log_warn("Gate: max iterations (#{config[:max_iterations]}) reached — stopping")
      { verdict: 'MAX_ITERATIONS', iterations: config[:max_iterations], last_message: last_message, log_file: log_file }
    end

    def self.parse_gate_verdict(output)
      output.each_line do |line|
        upper = line.strip.upcase
        return 'DONE' if DONE_KEYWORDS.any? { |kw| upper.include?(kw) }
        return 'ITERATE' if ITERATE_KEYWORDS.any? { |kw| upper.include?(kw) }
      end
      'ITERATE'
    end
  end
end

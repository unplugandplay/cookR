# frozen_string_literal: true

require 'open3'

module CookR
  class NativeRunner < AgentRunner
    def initialize(project_root, env)
      @project_root = project_root
      @env = env
      @child = nil
    end

    def run_agent(agent, model, prompt, &on_line)
      raise CookRError, 'opencode is not supported in native mode — it has no OS-level sandbox. Use --sandbox docker instead.' if agent == 'opencode'

      cmd, args = build_command(agent, model)
      env_vars = build_env

      output = ""
      Open3.popen3(env_vars, cmd, *args, chdir: @project_root) do |stdin, stdout, stderr, wait_thr|
        @child = wait_thr.pid

        stdin.write(prompt)
        stdin.close

        stdout.each_line do |line|
          output += line
          on_line.call(line.chomp) if on_line
        end

        stderr.read # Drain stderr

        wait_thr.value
      end

      @child = nil
      output
    rescue => err
      @child = nil
      raise err
    end

    def stop
      return unless @child

      begin
        Process.kill('TERM', @child)
        Timeout.timeout(5) do
          Process.wait(@child)
        end
      rescue Errno::ESRCH
        # Process already dead
      rescue Timeout::Error
        begin
          Process.kill('KILL', @child)
        rescue Errno::ESRCH
          # Process already dead
        end
      end
      @child = nil
    end

    private

    def build_command(agent, model)
      case agent
      when 'claude'
        ['claude', ['--model', model, '--permission-mode', 'acceptEdits', '-p']]
      when 'codex'
        ['codex', ['exec', '--model', model, '--full-auto', '--skip-git-repo-check', '-']]
      when 'kimi'
        ['kimi', ['--model', model, '--print', '--yolo', '--prompt', '-']]
      else
        raise CookRError, "Unsupported agent for native runner: #{agent}"
      end
    end

    def build_env
      env_vars = ENV.to_h
      @env.each do |entry|
        if entry.include?('=')
          key, val = entry.split('=', 2)
          env_vars[key] = val
        else
          val = ENV[entry]
          env_vars[entry] = val if val
        end
      end
      env_vars
    end
  end
end

require 'timeout'

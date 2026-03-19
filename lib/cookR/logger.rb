# frozen_string_literal: true

module CookR
  class Logger
    RESET = "\e[0m"
    BOLD = "\e[1m"
    RED = "\e[31m"
    GREEN = "\e[32m"
    YELLOW = "\e[33m"
    CYAN = "\e[36m"
    BLUE = "\e[34m"

    def self.log_phase(msg)
      puts "\n#{BLUE}══════════════════════════════════════#{RESET}"
      puts "#{BLUE}  #{msg}#{RESET}"
      puts "#{BLUE}══════════════════════════════════════#{RESET}\n"
    end

    def self.log_step(msg)
      puts "#{CYAN}▸ #{msg}#{RESET}"
    end

    def self.log_ok(msg)
      puts "#{GREEN}✓ #{msg}#{RESET}"
    end

    def self.log_warn(msg)
      puts "#{YELLOW}⚠ #{msg}#{RESET}"
    end

    def self.log_err(msg)
      puts "#{RED}✗ #{msg}#{RESET}"
    end

    def self.create_session_log(project_root)
      log_dir = File.join(project_root, '.cook', 'logs')
      FileUtils.mkdir_p(log_dir)
      ts = local_timestamp(:file)
      log_path = File.join(log_dir, "#{ts}.md")
      File.write(log_path, '')
      log_path
    end

    def self.append_to_log(log_file, step, iteration, output)
      timestamp = local_timestamp(:log)
      File.write(log_file, "## [#{step} #{iteration}] #{timestamp}\n\n#{output}\n\n---\n\n", mode: 'a')
    end

    def self.local_timestamp(fmt)
      d = Time.now
      date = "#{d.year}-#{format('%02d', d.month)}-#{format('%02d', d.day)}"
      time = "#{format('%02d', d.hour)}#{format('%02d', d.min)}#{format('%02d', d.sec)}"

      if fmt == :file
        "#{date}-#{time}"
      else
        time_str = time.scan(/../).join(':')
        "#{date} #{time_str}"
      end
    end
  end
end

require 'fileutils'

# frozen_string_literal: true

require 'optparse'
require_relative '../cookR'

module CookR
  class CLI
    BOLD = "\e[1m"
    RESET = "\e[0m"
    CYAN = "\e[36m"
    GREEN = "\e[32m"
    YELLOW = "\e[33m"
    RED = "\e[31m"
    BLUE = "\e[34m"

    DEFAULT_COOK_CONFIG_JSON = {
      agent: 'claude',
      sandbox: 'agent',
      steps: {
        work: {},
        review: {},
        gate: {},
        iterate: {},
        ralph: {}
      },
      env: ['KIMI_API_KEY']
    }.freeze

    DEFAULT_COOK_GITIGNORE = "logs/\nrace/\nfork/\ncompare-*.md\n"

    DEFAULT_COOK_DOCKERFILE = <<~DOCKERFILE
      FROM cook-sandbox
      # Add project-specific dependencies below.
      # Examples:
      #   RUN apt-get update && apt-get install -y python3 python3-pip
      #   RUN npm install -g typescript
    DOCKERFILE

    def initialize
      @cleanup_handlers = []
      setup_signal_handlers
    end

    def run(args)
      command = args.first

      case command
      when 'init'
        cmd_init(find_project_root)
      when 'rebuild'
        cmd_rebuild
      when 'doctor'
        cmd_doctor(args[1..-1])
      when 'help', '--help', '-h', nil
        usage
      else
        cmd_cook(args)
      end
    end

    private

    def setup_signal_handlers
      %w[INT TERM].each do |sig|
        Signal.trap(sig) do
          @cleanup_handlers.each(&:call)
          exit 1
        end
      end
    end

    def find_project_root
      `git rev-parse --show-toplevel 2>/dev/null`.strip
    rescue
      Dir.pwd
    end

    def usage
      puts <<~USAGE
        #{BOLD}cookR#{RESET} — sandboxed agent loop

        #{BOLD}Usage:#{RESET}
          cookR "work"                          Single LLM call (no review)
          cookR "work" review                   Work + review loop (default prompts)
          cookR "work" "review" "gate"          Work + review loop (custom prompts)
          cookR "work" review x3                Review loop repeated 3 times
          cookR "work" x3 review                Work repeated 3 times, then review
          cookR "work" review ralph 5 "gate"    Review loop + ralph outer loop
          cookR "work" v3 pick "criteria"       3 parallel versions, pick best
          cookR "A" vs "B" pick "criteria"      Fork-join: two approaches
          cookR "A" vs "B" merge "criteria"     Fork-join: synthesize best parts
          cookR "A" vs "B" compare              Fork-join: comparison document
          cookR init                            Set up COOK.md, config, and Dockerfile
          cookR doctor                          Check Docker + auth readiness

        #{BOLD}Options:#{RESET}
          --work PROMPT                   Override work step prompt
          --review PROMPT                 Override review step prompt
          --gate PROMPT                   Override gate step prompt
          --iterate PROMPT                Override iterate step prompt
          --max-iterations N              Max review iterations (default: 3)
          --agent AGENT                   Default agent (claude|codex|kimi|opencode)
          --model MODEL                   Default model (for default agent)
          --work-agent AGENT              Work step agent override
          --review-agent AGENT            Review step agent override
          --gate-agent AGENT              Gate step agent override
          --iterate-agent AGENT           Iterate step agent override
          --ralph-agent AGENT             Ralph gate step agent override
          --work-model MODEL              Work step model override
          --review-model MODEL            Review step model override
          --gate-model MODEL              Gate step model override
          --iterate-model MODEL           Iterate step model override
          --ralph-model MODEL             Ralph gate step model override
          --sandbox MODE                  Sandbox mode (agent|docker, default: agent)
          --hide-request                  Hide the templated request for each step
          -h, --help                      Show this help
      USAGE
      exit 1
    end

    def cmd_init(project_root)
      Logger.log_phase('Initialize project for cookR')

      FileUtils.mkdir_p(File.join(project_root, '.cook', 'logs'))

      files = [
        { path: 'COOK.md', content: Template::DEFAULT_COOK_MD },
        { path: '.cook/config.json', content: JSON.pretty_generate(DEFAULT_COOK_CONFIG_JSON) },
        { path: '.cook/Dockerfile', content: DEFAULT_COOK_DOCKERFILE },
        { path: '.cook/.gitignore', content: DEFAULT_COOK_GITIGNORE }
      ]

      files.each do |file|
        full_path = File.join(project_root, file[:path])
        if File.exist?(full_path)
          Logger.log_ok("#{file[:path]} already exists")
        else
          begin
            FileUtils.mkdir_p(File.dirname(full_path))
            File.write(full_path, file[:content])
            Logger.log_ok("#{file[:path]} created")
          rescue => err
            Logger.log_err("Failed to create #{file[:path]}: #{err}")
          end
        end
      end

      Logger.log_ok('Project initialized for cookR')
      Logger.log_step('Edit COOK.md to customize the agent loop prompts')
      Logger.log_step('Edit .cook/config.json to configure agent, sandbox, and env vars')
      Logger.log_step('Edit .cook/Dockerfile to add project-specific dependencies')
    end

    def cmd_rebuild
      Logger.log_phase('Rebuild sandbox image')
      # Docker rebuild logic would go here
      Logger.log_warn('Docker rebuild not yet implemented in Ruby version')
    end

    def cmd_doctor(args)
      Logger.log_phase('CookR doctor')

      project_root = find_project_root
      config = Config.load(project_root)

      # Parse flags
      parser = Parser.new(args)
      parsed_flags = parser.parsed_flags
      plan = resolve_agent_plan(parsed_flags, config)

      Logger.log_step("Default:     #{plan[:default_agent]}:#{plan[:default_model]}")
      Logger.log_step("Work:        #{plan[:step_config][:work][:agent]}:#{plan[:step_config][:work][:model]}")
      Logger.log_step("Review:      #{plan[:step_config][:review][:agent]}:#{plan[:step_config][:review][:model]}")
      Logger.log_step("Gate:        #{plan[:step_config][:gate][:agent]}:#{plan[:step_config][:gate][:model]}")
      Logger.log_step("Iterate:     #{plan[:step_config][:iterate][:agent]}:#{plan[:step_config][:iterate][:model]}")
      Logger.log_step("Ralph:       #{plan[:step_config][:ralph][:agent]}:#{plan[:step_config][:ralph][:model]}")

      all_good = true
      used_modes = plan[:step_config].values.map { |v| v[:sandbox] }.uniq
      Logger.log_step("Sandbox modes: #{used_modes.join(', ')}")

      if used_modes.include?('docker')
        # Check docker
        if system('docker ps > /dev/null 2>&1')
          Logger.log_ok('Docker daemon reachable')
        else
          all_good = false
          Logger.log_err('Docker daemon not reachable')
        end
      end

      if used_modes.include?('agent')
        plan[:run_agents].each do |agent|
          next if agent == 'opencode'  # opencode is not a CLI tool
          if system("which #{agent} > /dev/null 2>&1")
            Logger.log_ok("#{agent} CLI found on PATH")
          else
            all_good = false
            Logger.log_err("#{agent} CLI not found on PATH")
          end
        end
      end

      plan[:run_agents].each do |agent|
        result = check_auth(agent, config, used_modes.to_set)
        if result[:ok]
          Logger.log_ok(result[:msg])
        else
          all_good = false
          Logger.log_warn(result[:msg])
        end
      end

      if all_good
        Logger.log_ok('Doctor checks passed')
      else
        Logger.log_warn('Doctor found issues')
        exit 1
      end
    end

    def cmd_cook(args)
      project_root = find_project_root
      parser = Parser.new(args)
      ast = parser.parse
      parsed_flags = parser.parsed_flags
      config = Config.load(project_root)
      plan = resolve_agent_plan(parsed_flags, config)

      used_modes = plan[:step_config].values.map { |v| v[:sandbox] }.uniq
      sandbox_label = used_modes.length == 1 ? used_modes.first : used_modes.join(', ')

      banner_lines = [
        "#{BOLD}cookR#{RESET} — agent loop",
        '',
        "  Default:     #{plan[:default_agent]}:#{plan[:default_model]}",
        "  Sandbox:     #{sandbox_label}",
        "  Work:        #{plan[:step_config][:work][:agent]}:#{plan[:step_config][:work][:model]}",
        "  Review:      #{plan[:step_config][:review][:agent]}:#{plan[:step_config][:review][:model]}",
        "  Gate:        #{plan[:step_config][:gate][:agent]}:#{plan[:step_config][:gate][:model]}",
        "  Iterate:     #{plan[:step_config][:iterate][:agent]}:#{plan[:step_config][:iterate][:model]}",
        "  Ralph:       #{plan[:step_config][:ralph][:agent]}:#{plan[:step_config][:ralph][:model]}",
        "  Project:     #{project_root}"
      ]

      max_len = banner_lines.map { |l| l.gsub(/\e\[[0-9;]*m/, '').length }.max
      puts "\u250C\u2500#{'─' * max_len}\u2500\u2510"
      banner_lines.each do |line|
        visible = line.gsub(/\e\[[0-9;]*m/, '').length
        padding = ' ' * [0, max_len - visible].max
        puts "\u2502 #{line}#{padding} \u2502"
      end
      puts "\u2514\u2500#{'─' * max_len}\u2500\u2518"

      cook_md = Template.load_cook_md(project_root)

      ctx = {
        project_root: project_root,
        config: config,
        flags: parsed_flags,
        step_config: plan[:step_config],
        run_agents: plan[:run_agents],
        cook_md: cook_md,
        show_request: parsed_flags[:show_request],
        last_message: ''
      }

      executor = Executor.new(@cleanup_handlers)
      executor.execute(ast, ctx)
    end

    def resolve_agent_plan(flags, config)
      default_agent = flags[:agent] || config[:agent]
      default_model = flags[:model] || config[:model] || default_model_for_agent(default_agent)

      step_config = {}
      %i[work review gate iterate ralph].each do |step|
        step_config[step] = resolve_step_selection(flags, config, step, default_agent, default_model)
      end

      run_agents = step_config.values.map { |v| v[:agent] }.uniq

      {
        default_agent: default_agent,
        default_model: default_model,
        step_config: step_config,
        run_agents: run_agents
      }
    end

    def resolve_step_selection(flags, config, step, default_agent, default_model)
      config_step = config[:steps][step] || {}

      fallback_step = nil
      fallback_step = :work if step == :iterate
      fallback_step = :gate if step == :ralph
      fallback_config = fallback_step ? config[:steps][fallback_step] : nil

      agent_flag = flags["#{step}_agent".to_sym]
      agent = agent_flag || config_step[:agent] || fallback_config&.fetch(:agent, nil) || default_agent

      model_flag = flags["#{step}_model".to_sym]
      model = model_flag || config_step[:model] || fallback_config&.fetch(:model, nil) ||
              (agent == default_agent ? default_model : default_model_for_agent(agent))

      sandbox = config_step[:sandbox] || fallback_config&.fetch(:sandbox, nil) || flags[:sandbox] || config[:sandbox]

      { agent: agent, model: model, sandbox: sandbox }
    end

    def default_model_for_agent(agent)
      case agent
      when 'claude' then 'opus'
      when 'codex' then 'gpt-5-codex'
      when 'kimi' then 'kimi-k2-0711-preview'
      when 'opencode' then 'gpt-5'
      else 'opus'
      end
    end

    def check_auth(agent, config, used_modes)
      case agent
      when 'claude'
        check_claude_auth(config, used_modes)
      when 'codex'
        check_codex_auth(config)
      when 'kimi'
        check_kimi_auth(config)
      when 'opencode'
        check_opencode_auth(config)
      else
        { ok: false, msg: "Unknown agent: #{agent}" }
      end
    end

    def check_claude_auth(config, used_modes)
      home = Dir.home
      if File.exist?(File.join(home, '.claude', '.credentials.json'))
        return { ok: true, msg: 'Claude auth: ~/.claude/.credentials.json found (portable)' }
      end
      if ENV['CLAUDE_CODE_OAUTH_TOKEN']
        if config[:env].include?('CLAUDE_CODE_OAUTH_TOKEN')
          return { ok: true, msg: 'Claude auth: CLAUDE_CODE_OAUTH_TOKEN set and passed through' }
        end
        return { ok: false, msg: 'Claude auth: CLAUDE_CODE_OAUTH_TOKEN is set but missing from .cook/config.json env passthrough' }
      end
      # Check host login
      begin
        out = `claude auth status 2>/dev/null`.strip
        parsed = JSON.parse(out)
        if parsed['loggedIn']
          if used_modes.include?('docker')
            return { ok: false, msg: 'Claude auth: host is logged in but not portable to Docker. Run `claude login` to create ~/.claude/.credentials.json or set CLAUDE_CODE_OAUTH_TOKEN.' }
          end
          return { ok: true, msg: 'Claude auth: host is logged in (sufficient for native mode)' }
        end
      rescue
        # fall through
      end
      { ok: false, msg: 'Claude auth: no credentials detected. Run `claude login` or set CLAUDE_CODE_OAUTH_TOKEN.' }
    end

    def check_codex_auth(config)
      home = Dir.home
      if File.exist?(File.join(home, '.codex', 'auth.json'))
        return { ok: true, msg: 'Codex auth: ~/.codex/auth.json found (portable)' }
      end
      if ENV['OPENAI_API_KEY']
        if config[:env].include?('OPENAI_API_KEY')
          return { ok: true, msg: 'Codex auth: OPENAI_API_KEY set and passed through' }
        end
        return { ok: false, msg: 'Codex auth: OPENAI_API_KEY is set but missing from .cook/config.json env passthrough' }
      end
      { ok: false, msg: 'Codex auth: no credentials detected. Set OPENAI_API_KEY or run codex login.' }
    end

    def check_kimi_auth(config)
      home = Dir.home
      # Kimi stores auth in ~/.kimi/config.toml or ~/.kimi/credentials
      if File.exist?(File.join(home, '.kimi', 'config.toml')) ||
         File.exist?(File.join(home, '.kimi', 'credentials'))
        return { ok: true, msg: 'Kimi auth: ~/.kimi/config.toml or credentials found' }
      end
      if ENV['KIMI_API_KEY']
        if config[:env].include?('KIMI_API_KEY')
          return { ok: true, msg: 'Kimi auth: KIMI_API_KEY set and passed through' }
        end
        return { ok: false, msg: 'Kimi auth: KIMI_API_KEY is set but missing from .cook/config.json env passthrough' }
      end
      { ok: false, msg: 'Kimi auth: no credentials detected. Run `kimi login` or set KIMI_API_KEY.' }
    end

    def check_opencode_auth(config)
      home = Dir.home
      if File.exist?(File.join(home, '.local', 'share', 'opencode', 'auth.json')) ||
         File.exist?(File.join(home, '.config', 'opencode', 'opencode.json'))
        return { ok: true, msg: 'OpenCode auth: local auth/config file found (portable)' }
      end
      %w[OPENAI_API_KEY ANTHROPIC_API_KEY].each do |name|
        next unless ENV[name]
        if config[:env].include?(name)
          return { ok: true, msg: "OpenCode auth: #{name} set and passed through" }
        end
        return { ok: false, msg: "OpenCode auth: #{name} is set but missing from .cook/config.json env passthrough" }
      end
      { ok: false, msg: 'OpenCode auth: no credentials detected. Set OPENAI_API_KEY or ANTHROPIC_API_KEY.' }
    end
  end
end

require 'fileutils'
require 'json'
require 'set'

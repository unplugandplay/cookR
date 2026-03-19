# frozen_string_literal: true

module CookR
  class Config
    DEFAULTS = {
      sandbox: 'agent',
      env: ['CLAUDE_CODE_OAUTH_TOKEN', 'KIMI_API_KEY'],
      animation: 'strip',
      agent: 'claude',
      steps: {
        work: {},
        review: {},
        gate: {},
        iterate: {},
        ralph: {}
      }
    }.freeze

    VALID_AGENTS = %w[claude codex kimi opencode].freeze
    VALID_SANDBOXES = %w[agent docker].freeze
    VALID_ANIMATIONS = %w[flame strip campfire pot pulse].freeze

    def self.load(project_root)
      config_path = File.join(project_root, '.cook', 'config.json')
      return DEFAULTS.dup unless File.exist?(config_path)

      begin
        raw = File.read(config_path)
        parsed = JSON.parse(raw, symbolize_names: true)

        user_env = parsed[:env].is_a?(Array) ? parsed[:env].select { |v| v.is_a?(String) } : []
        env = (DEFAULTS[:env] + user_env).uniq

        animation = VALID_ANIMATIONS.include?(parsed[:animation]) ? parsed[:animation] : DEFAULTS[:animation]
        agent = VALID_AGENTS.include?(parsed[:agent]) ? parsed[:agent] : DEFAULTS[:agent]
        model = parsed[:model].is_a?(String) && !parsed[:model].strip.empty? ? parsed[:model] : nil

        steps = {}
        %i[work review gate iterate ralph].each do |step|
          steps[step] = parse_step_config(parsed.dig(:steps, step))
        end

        sandbox = if parsed[:sandbox] == 'none'
                    Logger.log_warn('sandbox: "none" is no longer supported, using "agent"')
                    'agent'
                  elsif VALID_SANDBOXES.include?(parsed[:sandbox])
                    parsed[:sandbox]
                  else
                    DEFAULTS[:sandbox]
                  end

        {
          sandbox: sandbox,
          env: env,
          animation: animation,
          agent: agent,
          model: model,
          steps: steps
        }
      rescue => err
        Logger.log_warn("Malformed .cook/config.json: #{err}")
        DEFAULTS.dup
      end
    end

    def self.parse_step_config(value)
      return {} unless value.is_a?(Hash)

      parsed = {}
      parsed[:agent] = value[:agent] if VALID_AGENTS.include?(value[:agent])
      parsed[:model] = value[:model] if value[:model].is_a?(String) && !value[:model].strip.empty?
      parsed[:sandbox] = value[:sandbox] if VALID_SANDBOXES.include?(value[:sandbox])
      parsed
    end
  end
end

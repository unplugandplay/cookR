# frozen_string_literal: true

module CookR
  class Parser
    attr_reader :parsed_flags

    RESERVED_KEYWORDS = %w[review ralph race repeat vs pick merge compare].freeze
    XN_PATTERN = /^x(\d+)$/i
    VN_PATTERN = /^v(\d+)$/i
    BARE_NUMBER = /^\d+$/

    VALUE_FLAGS = %w[
      --work --review --gate --iterate
      --model --agent --sandbox
      --work-agent --review-agent --gate-agent --iterate-agent --ralph-agent
      --work-model --review-model --gate-model --iterate-model --ralph-model
      --max-iterations
    ].freeze

    BOOLEAN_FLAGS = %w[--hide-request].freeze

    def initialize(args)
      @args = args.dup
      @parsed_flags = separate_flags(@args)
    end

    def parse
      positional = @parsed_flags.delete(:positional)

      if positional.empty?
        if @parsed_flags[:work]
          ast = { type: :work, prompt: @parsed_flags[:work] }
          if @parsed_flags[:review] || @parsed_flags[:gate]
            ast = {
              type: :review,
              inner: ast,
              review_prompt: @parsed_flags[:review],
              gate_prompt: @parsed_flags[:gate],
              iterate_prompt: @parsed_flags[:iterate],
              max_iterations: @parsed_flags[:max_iterations] || 3
            }
          end
          return ast
        end
        raise CookRError, 'Work prompt is required'
      end

      has_vs = positional.any? { |t| t.downcase == 'vs' }

      if has_vs
        parse_vs_branches(positional)
      else
        parse_pipeline(positional)
      end
    end

    private

    def separate_flags(args)
      flags = {}
      positional = []
      i = 0

      while i < args.length
        arg = args[i]
        if arg.start_with?('--')
          if arg.include?('=')
            key, *rest = arg.split('=')
            flags[key_to_sym(key)] = rest.join('=')
          elsif VALUE_FLAGS.include?(arg)
            if i + 1 < args.length && !args[i + 1].start_with?('--')
              flags[key_to_sym(arg)] = args[i + 1]
              i += 1
            end
          elsif BOOLEAN_FLAGS.include?(arg)
            flags[:show_request] = false if arg == '--hide-request'
          end
        else
          positional << arg
        end
        i += 1
      end

      flags[:positional] = positional
      flags[:show_request] = true unless flags.key?(:show_request)

      # Parse numeric flags
      flags[:max_iterations] = flags[:max_iterations].to_i if flags[:max_iterations]

      flags
    end

    def key_to_sym(key)
      key.sub(/^--/, '').gsub('-', '_').to_sym
    end

    def is_reserved(token)
      RESERVED_KEYWORDS.include?(token.downcase) || XN_PATTERN.match?(token) || VN_PATTERN.match?(token)
    end

    def is_bare_number(token)
      BARE_NUMBER.match?(token)
    end

    def parse_pipeline(tokens)
      raise CookRError, 'Work prompt is required' if tokens.empty?
      raise CookRError, "Work prompt is required (got reserved keyword \"#{tokens[0]}\")" if is_reserved(tokens[0]) || is_bare_number(tokens[0])

      i = 1
      current = { type: :work, prompt: @parsed_flags[:work] || tokens[0] }

      # Check for implicit review mode
      if i < tokens.length && !is_reserved(tokens[i])
        positional_prompts = []
        implicit_max_iterations = nil

        while i < tokens.length && !is_reserved(tokens[i])
          if is_bare_number(tokens[i])
            implicit_max_iterations = tokens[i].to_i
            i += 1
            break
          end
          positional_prompts << tokens[i]
          i += 1
        end

        if positional_prompts.any? || implicit_max_iterations
          current = {
            type: :review,
            inner: current,
            review_prompt: @parsed_flags[:review] || positional_prompts[0],
            gate_prompt: @parsed_flags[:gate] || positional_prompts[1],
            iterate_prompt: @parsed_flags[:iterate] || positional_prompts[2],
            max_iterations: implicit_max_iterations || @parsed_flags[:max_iterations] || 3
          }
        end
      end

      # Continue scanning for keywords
      while i < tokens.length
        token = tokens[i]
        lower = token.downcase

        # xN / repeat N
        x_match = token.match(XN_PATTERN)
        if x_match
          count = x_match[1].to_i
          if count > 1
            current = { type: :repeat, inner: current, count: count }
          end
          i += 1
          next
        end

        if lower == 'repeat'
          i += 1
          raise CookRError, 'repeat requires a number (e.g., repeat 3)' if i >= tokens.length || !is_bare_number(tokens[i])
          count = tokens[i].to_i
          if count > 1
            current = { type: :repeat, inner: current, count: count }
          end
          i += 1
          next
        end

        # review keyword
        if lower == 'review'
          i += 1
          review_prompt = @parsed_flags[:review]
          gate_prompt = @parsed_flags[:gate]
          iterate_prompt = @parsed_flags[:iterate]
          max_iterations = @parsed_flags[:max_iterations] || 3

          prompts = []
          while i < tokens.length && !is_reserved(tokens[i])
            if is_bare_number(tokens[i])
              max_iterations = tokens[i].to_i
              i += 1
              break
            end
            prompts << tokens[i]
            i += 1
          end

          review_prompt ||= prompts[0]
          gate_prompt ||= prompts[1]
          iterate_prompt ||= prompts[2]

          current = {
            type: :review,
            inner: current,
            review_prompt: review_prompt,
            gate_prompt: gate_prompt,
            iterate_prompt: iterate_prompt,
            max_iterations: max_iterations
          }
          next
        end

        # ralph keyword
        if lower == 'ralph'
          i += 1
          max_tasks = 100

          if i < tokens.length && is_bare_number(tokens[i])
            max_tasks = tokens[i].to_i
            i += 1
          end

          raise CookRError, 'ralph requires a gate prompt string' if i >= tokens.length || is_reserved(tokens[i]) || is_bare_number(tokens[i])
          gate_prompt = tokens[i]
          i += 1

          current = { type: :ralph, inner: current, max_tasks: max_tasks, gate_prompt: gate_prompt }
          next
        end

        # vN / race N
        v_match = token.match(VN_PATTERN)
        if v_match || lower == 'race'
          count = nil
          if v_match
            count = v_match[1].to_i
            i += 1
          else
            i += 1
            raise CookRError, 'race requires a number (e.g., race 3)' if i >= tokens.length || !is_bare_number(tokens[i])
            count = tokens[i].to_i
            i += 1
          end

          next if count <= 1

          branches = Array.new(count) { Marshal.load(Marshal.dump(current)) }

          resolver = :pick
          criteria = nil

          if i < tokens.length
            resolver_token = tokens[i].downcase
            if %w[pick merge compare].include?(resolver_token)
              resolver = resolver_token.to_sym
              i += 1
              if resolver != :compare && i < tokens.length && !is_reserved(tokens[i]) && !is_bare_number(tokens[i])
                criteria = tokens[i]
                i += 1
              end
            elsif !is_reserved(tokens[i]) && !is_bare_number(tokens[i])
              resolver = :pick
              criteria = tokens[i]
              i += 1
            end
          end

          current = { type: :composition, branches: branches, resolver: resolver, criteria: criteria }

          # Check for second-level composition
          if resolver != :compare && i < tokens.length
            next_token = tokens[i]
            next_match = next_token.match(VN_PATTERN)
            if next_match || next_token.downcase == 'race'
              count2 = nil
              if next_match
                count2 = next_match[1].to_i
                i += 1
              else
                i += 1
                raise CookRError, 'race requires a number (e.g., race 3)' if i >= tokens.length || !is_bare_number(tokens[i])
                count2 = tokens[i].to_i
                i += 1
              end

              if count2 > 1
                second_branches = Array.new(count2) { Marshal.load(Marshal.dump(current)) }
                resolver2 = :pick
                criteria2 = nil

                if i < tokens.length
                  r2 = tokens[i].downcase
                  if %w[pick merge compare].include?(r2)
                    resolver2 = r2.to_sym
                    i += 1
                    if resolver2 != :compare && i < tokens.length
                      criteria2 = tokens[i]
                      i += 1
                    end
                  elsif !is_reserved(tokens[i]) && !is_bare_number(tokens[i])
                    resolver2 = :pick
                    criteria2 = tokens[i]
                    i += 1
                  end
                end

                current = { type: :composition, branches: second_branches, resolver: resolver2, criteria: criteria2 }
              end
            end
          end
          next
        end

        # pick / merge / compare without preceding vN
        if %w[pick merge compare].include?(lower)
          i += 1
          next
        end

        raise CookRError, "Unknown token \"#{token}\". Expected a keyword (review, ralph, repeat, race, vs, pick, merge, compare) or a pattern like x3, v3."
      end

      current
    end

    def parse_vs_branches(positional)
      segments = []
      current_segment = []
      resolver_tokens = []
      past_last_branch = false

      positional.each do |token|
        lower = token.downcase

        if lower == 'vs' && !past_last_branch
          raise CookRError, 'Empty branch before "vs"' if current_segment.empty?
          segments << current_segment
          current_segment = []
        elsif segments.any? && !past_last_branch && %w[pick merge compare].include?(lower)
          segments << current_segment unless current_segment.empty?
          current_segment = []
          past_last_branch = true
          resolver_tokens << token
        elsif past_last_branch
          resolver_tokens << token
        else
          current_segment << token
        end
      end

      segments << current_segment unless past_last_branch || current_segment.empty?

      raise CookRError, 'vs requires at least 2 branches' if segments.length < 2

      branches = segments.map { |seg| parse_pipeline(seg) }

      resolver = :pick
      criteria = nil
      r_token_idx = 0

      if resolver_tokens.any?
        resolver_name = resolver_tokens[0].downcase
        if %w[pick merge compare].include?(resolver_name)
          resolver = resolver_name.to_sym
          r_token_idx = 1
          if resolver != :compare && r_token_idx < resolver_tokens.length
            criteria = resolver_tokens[r_token_idx]
            r_token_idx += 1
          end
        end
      end

      ast = { type: :composition, branches: branches, resolver: resolver, criteria: criteria }

      # Check for second-level composition
      if resolver != :compare && r_token_idx < resolver_tokens.length
        next_token = resolver_tokens[r_token_idx]
        v_match2 = next_token.match(VN_PATTERN)
        if v_match2 || next_token.downcase == 'race'
          count2 = nil
          if v_match2
            count2 = v_match2[1].to_i
            r_token_idx += 1
          else
            r_token_idx += 1
            raise CookRError, 'race requires a number' if r_token_idx >= resolver_tokens.length
            count2 = resolver_tokens[r_token_idx].to_i
            r_token_idx += 1
          end

          if count2 > 1
            second_branches = Array.new(count2) { Marshal.load(Marshal.dump(ast)) }
            resolver2 = :pick
            criteria2 = nil

            if r_token_idx < resolver_tokens.length
              r2 = resolver_tokens[r_token_idx].downcase
              if %w[pick merge compare].include?(r2)
                resolver2 = r2.to_sym
                r_token_idx += 1
                if resolver2 != :compare && r_token_idx < resolver_tokens.length
                  criteria2 = resolver_tokens[r_token_idx]
                  r_token_idx += 1
                end
              end
            end

            ast = { type: :composition, branches: second_branches, resolver: resolver2, criteria: criteria2 }
          end
        end
      end

      ast
    end
  end
end

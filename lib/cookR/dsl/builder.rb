# frozen_string_literal: true

module CookR
  module DSL
    class Builder
      def initialize
        @ast = nil
      end

      def to_ast
        @ast
      end

      # Entry point: cook "prompt" do ... end
      def cook(prompt = nil, &block)
        if block_given?
          builder = BlockBuilder.new(prompt)
          builder.instance_eval(&block)
          @ast = builder.to_ast
        else
          @ast = { type: :work, prompt: prompt }
        end
        @ast
      end

      # VS mode: cook("A") vs cook("B") pick("criteria")
      def vs(*branches, resolver: :pick, criteria: nil)
        @ast = {
          type: :composition,
          branches: branches,
          resolver: resolver,
          criteria: criteria
        }
      end

      # Shorthand: work "prompt"
      def work(prompt)
        { type: :work, prompt: prompt }
      end
    end

    class BlockBuilder
      def initialize(prompt = nil)
        @prompt = prompt
        @chain = []
      end

      def review(review_prompt = nil, gate_prompt = nil, iterate_prompt = nil, max_iterations: 3)
        @chain << {
          type: :review,
          review_prompt: review_prompt,
          gate_prompt: gate_prompt,
          iterate_prompt: iterate_prompt,
          max_iterations: max_iterations
        }
        self
      end

      def repeat(count)
        @chain << { type: :repeat, count: count }
        self
      end
      alias x repeat

      def ralph(max_tasks = 100, gate_prompt = nil)
        if gate_prompt.nil? && max_tasks.is_a?(String)
          gate_prompt = max_tasks
          max_tasks = 100
        end
        @chain << {
          type: :ralph,
          max_tasks: max_tasks,
          gate_prompt: gate_prompt
        }
        self
      end

      def work(prompt)
        @chain << { type: :work, prompt: prompt }
        self
      end

      def to_ast
        return { type: :work, prompt: @prompt } if @chain.empty? && @prompt
        return nil if @chain.empty?

        # Find or create work node
        work_idx = @chain.find_index { |n| n[:type] == :work }
        
        if work_idx
          current = @chain[work_idx]
        elsif @prompt
          current = { type: :work, prompt: @prompt }
        else
          return nil
        end

        # Apply each modifier in order (wrapping inside-out)
        @chain.each do |node|
          next if node[:type] == :work

          case node[:type]
          when :review
            current = {
              type: :review,
              inner: current,
              review_prompt: node[:review_prompt],
              gate_prompt: node[:gate_prompt],
              iterate_prompt: node[:iterate_prompt],
              max_iterations: node[:max_iterations]
            }
          when :repeat
            current = {
              type: :repeat,
              inner: current,
              count: node[:count]
            }
          when :ralph
            current = {
              type: :ralph,
              inner: current,
              max_tasks: node[:max_tasks],
              gate_prompt: node[:gate_prompt]
            }
          end
        end

        current
      end
    end

    # Composition DSL for parallel branches
    class CompositionBuilder
      def initialize(resolver: :pick, criteria: nil)
        @resolver = resolver
        @criteria = criteria
        @branches = []
      end

      def branch(&block)
        builder = BlockBuilder.new
        builder.instance_eval(&block)
        @branches << builder.to_ast
      end

      def to_ast
        {
          type: :composition,
          branches: @branches,
          resolver: @resolver,
          criteria: @criteria
        }
      end
    end

    # VS sugar: cook1.vs(cook2).pick("criteria")
    class CookBranch
      def initialize(ast)
        @ast = ast
      end

      def vs(other)
        CompositionDSL.new(@ast, other)
      end

      def to_ast
        @ast
      end
    end

    class CompositionDSL
      def initialize(left, right)
        @branches = [left, right]
      end

      def vs(other)
        @branches << other
        self
      end

      def pick(criteria = nil)
        {
          type: :composition,
          branches: @branches,
          resolver: :pick,
          criteria: criteria
        }
      end

      def merge(criteria = nil)
        {
          type: :composition,
          branches: @branches,
          resolver: :merge,
          criteria: criteria
        }
      end

      def compare
        {
          type: :composition,
          branches: @branches,
          resolver: :compare,
          criteria: nil
        }
      end
    end
  end
end

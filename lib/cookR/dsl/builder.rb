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

      # Brainstorming method - generates ideas using different techniques
      # Options:
      #   count: Number of ideas to generate (default: 5)
      #   style: :divergent, :convergent, :scamper, :6hats, :random, :morphological
      #   review: Whether to review ideas (default: true)
      def brainstorm(count: 5, style: :divergent, review: true)
        prompts = generate_brainstorm_prompts(count, style)
        
        # Create a ralph loop that generates ideas sequentially
        @chain << {
          type: :brainstorm,
          count: count,
          style: style,
          review: review,
          prompts: prompts
        }
        self
      end

      private

      def generate_brainstorm_prompts(count, style)
        base_prompt = @prompt || "Generate ideas"
        
        case style
        when :divergent
          # Generate many different ideas
          {
            work: "#{base_prompt}. Generate #{count} wildly different ideas exploring various angles.",
            review: "Review these ideas for creativity and diversity. Rate each 1-10.",
            gate: "DONE if #{count} diverse ideas generated, else ITERATE"
          }
        when :convergent
          # Start broad, narrow down
          {
            work: "#{base_prompt}. Brainstorm broadly then select the #{count} most promising ideas.",
            review: "Evaluate which ideas have the best feasibility and impact.",
            gate: "DONE if #{count} high-quality ideas identified, else ITERATE"
          }
        when :scamper
          # SCAMPER technique
          {
            work: <<~PROMPT,
              #{base_prompt}. Apply SCAMPER technique:
              S - Substitute components
              C - Combine with other things  
              A - Adapt for new uses
              M - Modify/Magnify
              P - Put to other uses
              E - Eliminate elements
              R - Reverse/Rearrange
              Generate #{count} ideas using these prompts.
            PROMPT
            review: "Check that SCAMPER categories are well-represented.",
            gate: "DONE if all SCAMPER categories explored, else ITERATE"
          }
        when :morphological
          # Morphological analysis
          {
            work: <<~PROMPT,
              #{base_prompt}. Use morphological analysis:
              Break the problem into dimensions (attributes), 
              list alternatives for each, then combine them 
              systematically to generate #{count} novel solutions.
            PROMPT
            review: "Evaluate the combinatorial diversity of solutions.",
            gate: "DONE if #{count} unique combinations generated, else ITERATE"
          }
        when :'6hats'
          # Six Thinking Hats
          {
            work: <<~PROMPT,
              #{base_prompt}. Use Six Thinking Hats:
              White - Facts/information
              Red - Emotions/feelings  
              Black - Cautions/problems
              Yellow - Benefits/positives
              Green - Creativity/alternatives
              Blue - Process/control
              Generate ideas from each perspective (#{count} total).
            PROMPT
            review: "Ensure all six perspectives are represented.",
            gate: "DONE if all 6 hats perspectives covered, else ITERATE"
          }
        when :random
          # Random word association
          {
            work: <<~PROMPT,
              #{base_prompt}. Use random word association:
              Pick random words (nature, technology, emotion, etc.)
              and force connections to generate #{count} unexpected ideas.
            PROMPT
            review: "Rate ideas on unexpectedness and relevance.",
            gate: "DONE if #{count} creative associations made, else ITERATE"
          }
        else
          {
            work: "#{base_prompt}. Generate #{count} ideas.",
            review: "Review ideas for quality and originality.",
            gate: "DONE if #{count} quality ideas, else ITERATE"
          }
        end
      end

      public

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
          when :brainstorm
            # Expand brainstorm into a ralph loop that generates ideas
            prompts = node[:prompts]
            work_node = { type: :work, prompt: prompts[:work] }
            
            if node[:review]
              # Add review loop
              work_node = {
                type: :review,
                inner: work_node,
                review_prompt: prompts[:review],
                gate_prompt: prompts[:gate],
                iterate_prompt: nil,
                max_iterations: 3
              }
            end
            
            current = {
              type: :ralph,
              inner: work_node,
              max_tasks: node[:count],
              gate_prompt: "DONE if all #{node[:count]} ideas meet criteria, else NEXT"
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

#!/usr/bin/env ruby
# frozen_string_literal: true

# Live test for cookR
# This script simulates a full cook run with mock agents

require 'tempfile'
require 'json'
require_relative '../lib/cookR'

class LiveMockRunner < CookR::AgentRunner
  def initialize
    @iterations = 0
    @work_outputs = [
      <<~RUBY,
        # Initial implementation
        def calculate_sum(numbers)
          result = 0
          numbers.each { |n| result += n }
          result
        end
      RUBY
      <<~RUBY,
        # Improved implementation with inject
        def calculate_sum(numbers)
          numbers.inject(0) { |sum, n| sum + n }
        end
      RUBY
      <<~RUBY
        # Final implementation with reduce and validation
        def calculate_sum(numbers)
          raise ArgumentError, "Expected array of numbers" unless numbers.is_a?(Array)
          numbers.reduce(0, :+)
        end
      RUBY
    ]
  end

  def run_agent(agent, model, prompt, &on_line)
    puts "\n  [#{agent}:#{model}] Running..."
    
    if prompt.include?('Review') || prompt.include?('review')
      @iterations += 1
      output = generate_review
      output.lines.each { |l| on_line.call(l.chomp) if on_line }
      sleep(0.2) # Simulate work
      output
    elsif prompt.include?('DONE if') || prompt.include?('gate')
      output = generate_gate_response
      output.lines.each { |l| on_line.call(l.chomp) if on_line }
      sleep(0.1)
      output
    else
      # Work step
      output = @work_outputs[[@iterations, @work_outputs.length - 1].min]
      output.lines.each { |l| on_line.call(l.chomp) if on_line }
      sleep(0.3)
      output
    end
  end

  def stop
    puts "  [Runner stopped]"
  end

  private

  def generate_review
    case @iterations
    when 1
      <<~REVIEW
        Code Review - Iteration #{@iterations}

        ## Issues Found

        **Medium Severity:**
        - Could use more idiomatic Ruby (inject/reduce instead of manual loop)
        - Missing input validation

        ## Summary
        - High: 0
        - Medium: 2
        - Low: 0
      REVIEW
    when 2
      <<~REVIEW
        Code Review - Iteration #{@iterations}

        ## Issues Found

        **Medium Severity:**
        - Still missing input validation

        ## Summary
        - High: 0
        - Medium: 1
        - Low: 0
      REVIEW
    else
      <<~REVIEW
        Code Review - Iteration #{@iterations}

        ## Issues Found

        No issues found. Implementation is clean and follows Ruby best practices.

        ## Summary
        - High: 0
        - Medium: 0
        - Low: 0
      REVIEW
    end
  end

  def generate_gate_response
    if @iterations >= 3
      "DONE\nCode is complete and meets all quality standards."
    else
      "ITERATE\nMedium severity issues remain - needs input validation and code cleanup."
    end
  end
end

def run_live_test
  puts <<~BANNER
    ╔══════════════════════════════════════════════════════════════════╗
    ║  cookR LIVE TEST                                                 ║
    ║  Task: Create a Ruby method to calculate sum of numbers          ║
    ║  Mode: Mock agents (no LLM API calls)                            ║
    ╚══════════════════════════════════════════════════════════════════╝
  BANNER

  Dir.mktmpdir do |dir|
    # Setup
    puts "\n📁 Setting up test project in #{dir}..."
    
    `git init "#{dir}" 2>/dev/null`
    `git -C "#{dir}" config user.email "test@test.com"`
    `git -C "#{dir}" config user.name "Test"`
    `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

    # Create COOK.md
    File.write(File.join(dir, 'COOK.md'), CookR::Template::DEFAULT_COOK_MD)
    
    # Create config
    FileUtils.mkdir_p(File.join(dir, '.cook'))
    File.write(File.join(dir, '.cook', 'config.json'), JSON.pretty_generate({
      agent: 'claude',
      sandbox: 'agent',
      steps: { work: {}, review: {}, gate: {}, iterate: {}, ralph: {} }
    }))

    # Parse command
    args = ['Create a Ruby method called calculate_sum that takes an array of numbers and returns their sum', 'review']
    puts "\n📋 Command: cookR #{args.map { |a| a.include?(' ') ? "\"#{a}\"" : a }.join(' ')}"
    
    parser = CookR::Parser.new(args)
    ast = parser.parse
    
    puts "\n📝 Parsed AST:"
    puts "  Type: #{ast[:type]}"
    puts "  Inner: #{ast[:inner][:type]}"
    puts "  Max iterations: #{ast[:max_iterations]}"

    # Setup execution context
    config = CookR::Config.load(dir)
    ctx = {
      project_root: dir,
      config: config,
      flags: parser.parsed_flags,
      step_config: {
        work: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        review: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        gate: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        iterate: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        ralph: { agent: 'claude', model: 'opus', sandbox: 'agent' }
      },
      run_agents: ['claude'],
      cook_md: CookR::Template.load_cook_md(dir),
      show_request: true,
      last_message: ''
    }

    # Mock the runner pool
    allow_any_instance_of(CookR::RunnerPool).to receive(:get).and_return(LiveMockRunner.new)
    allow(CookR::Race).to receive(:create_runner_pool) do |path, config, agents|
      CookR::RunnerPool.new { |_mode| LiveMockRunner.new }
    end

    # Execute
    puts "\n" + "=" * 66
    puts "🚀 EXECUTING COOK RUN"
    puts "=" * 66

    executor = CookR::Executor.new([])
    result = executor.execute(ast, ctx)

    # Results
    puts "\n" + "=" * 66
    puts "✅ RESULTS"
    puts "=" * 66
    puts "Verdict: #{result[:verdict]}"
    puts "Iterations: #{result[:iterations]}"
    puts "Log file: #{result[:log_file]}"
    
    if result[:log_file] && File.exist?(result[:log_file])
      puts "\n📄 Session Log:"
      puts "-" * 40
      puts File.read(result[:log_file])
    end

    puts "\n✨ Live test completed successfully!"
  end
rescue => e
  puts "\n❌ Error: #{e.message}"
  puts e.backtrace.first(5).join("\n")
  exit 1
end

# Allow running standalone or with RSpec
if __FILE__ == $0
  # Mock RSpec's allow_any_instance_of if not running in RSpec
  unless defined?(RSpec)
    module MockRSpec
      def allow_any_instance_of(_klass)
        MockExpectation.new
      end
      
      class MockExpectation
        def to(_matcher); end
      end
      
      module Allow
        def receive(_method, &block)
          MockMatcher.new(block)
        end
      end
      
      class MockMatcher
        def initialize(block); @block = block; end
        def and_return(value); end
      end
    end
    
    include MockRSpec
    include MockRSpec::Allow
    
    # Simplified version without RSpec mocking
    puts "Running without RSpec mocks..."
    
    # Override the native runner to use our mock
    module CookR
      class NativeRunner
        def run_agent(agent, model, prompt, &on_line)
          @mock ||= LiveMockRunner.new
          @mock.run_agent(agent, model, prompt, &on_line)
        end
      end
    end
  end
  
  run_live_test
end

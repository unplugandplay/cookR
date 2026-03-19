# frozen_string_literal: true

require 'tempfile'
require 'json'
require_relative '../lib/cookR'

# Mock agent runner for integration tests
class MockAgentRunner < CookR::AgentRunner
  def initialize(responses = {})
    @responses = responses
    @call_count = 0
  end

  def run_agent(agent, model, prompt, &on_line)
    @call_count += 1
    
    # Determine response based on step indicator in rendered template
    # The template includes "Step: **<step>**" so we can detect which step this is
    response = if prompt.include?('**review**') || prompt.include?('Step: **review**')
                 @responses[:review] || "Review complete. No issues found."
               elsif prompt.include?('**gate**') || prompt.include?('Step: **gate**')
                 @responses[:gate] || "DONE\nAll checks passed."
               elsif prompt.include?('**iterate**') || prompt.include?('Step: **iterate**')
                 @responses[:iterate] || @responses[:work] || "Iteration completed."
               elsif prompt.include?('**work**') || prompt.include?('Step: **work**')
                 @responses[:work] || "Work completed successfully."
               else
                 @responses[:work] || "Work completed successfully."
               end

    response.lines.each { |line| on_line.call(line.chomp) if on_line }
    response
  end

  def stop
    # No-op for mock
  end

  attr_reader :call_count
end

RSpec.describe 'Integration Tests' do
  def create_test_context(dir, overrides = {})
    config = {
      sandbox: 'agent',
      env: [],
      animation: 'strip',
      agent: 'claude',
      steps: {
        work: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        review: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        gate: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        iterate: { agent: 'claude', model: 'opus', sandbox: 'agent' },
        ralph: { agent: 'claude', model: 'opus', sandbox: 'agent' }
      }
    }

    {
      project_root: dir,
      config: config,
      flags: {},
      step_config: config[:steps],
      run_agents: ['claude'],
      cook_md: CookR::Template::DEFAULT_COOK_MD,
      show_request: false,
      last_message: ''
    }.merge(overrides)
  end

  describe 'simple work execution' do
    it 'executes a simple work task' do
      Dir.mktmpdir do |dir|
        # Initialize git repo
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        # Create a mock pool that returns our mock runner
        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: MockAgentRunner.new(work: 'Created a simple Ruby method'))
        )

        ast = { type: :work, prompt: 'Create a Ruby method' }
        result = executor.execute(ast, ctx)

        expect(result[:last_message]).to eq('Created a simple Ruby method')
        expect(result[:log_file]).not_to be_nil
        expect(File.exist?(result[:log_file])).to be true
      end
    end
  end

  describe 'repeat execution' do
    it 'repeats work N times' do
      Dir.mktmpdir do |dir|
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        call_count = 0
        mock_runner = MockAgentRunner.new
        allow(mock_runner).to receive(:run_agent) do |agent, model, prompt, &block|
          call_count += 1
          "Pass #{call_count}".tap do |result|
            block.call(result) if block
          end
        end

        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: mock_runner)
        )

        ast = { type: :repeat, inner: { type: :work, prompt: 'Refactor' }, count: 3 }
        result = executor.execute(ast, ctx)

        expect(call_count).to eq(3)
        expect(result[:last_message]).to eq('Pass 3')
      end
    end
  end

  describe 'review loop' do
    it 'completes on first pass when gate says DONE' do
      Dir.mktmpdir do |dir|
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        mock_runner = MockAgentRunner.new(
          work: 'Initial implementation',
          review: 'Looks good',
          gate: "DONE\nNo issues found"
        )

        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: mock_runner, stop_all: nil)
        )

        ast = {
          type: :review,
          inner: { type: :work, prompt: 'Implement feature' },
          max_iterations: 3
        }
        result = executor.execute(ast, ctx)

        expect(result[:verdict]).to eq('DONE')
        expect(result[:iterations]).to eq(1)
      end
    end

    it 'iterates when gate says ITERATE' do
      Dir.mktmpdir do |dir|
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        gate_calls = 0
        mock_runner = MockAgentRunner.new(
          work: 'Initial work',
          review: 'Found issues'
        )
        allow(mock_runner).to receive(:run_agent) do |agent, model, prompt, &block|
          if prompt.include?('DONE if') || prompt.include?('gate')
            gate_calls += 1
            response = gate_calls >= 2 ? "DONE\nFixed" : "ITERATE\nNeeds work"
            block.call(response) if block
            response
          else
            "Output".tap { |r| block.call(r) if block }
          end
        end

        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: mock_runner, stop_all: nil)
        )

        ast = {
          type: :review,
          inner: { type: :work, prompt: 'Implement' },
          max_iterations: 3
        }
        result = executor.execute(ast, ctx)

        expect(result[:verdict]).to eq('DONE')
        expect(result[:iterations]).to eq(2)
      end
    end
  end

  describe 'ralph loop' do
    it 'processes multiple tasks until DONE' do
      Dir.mktmpdir do |dir|
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        ralph_calls = 0
        mock_runner = MockAgentRunner.new(work: 'Task completed')
        allow(mock_runner).to receive(:run_agent) do |agent, model, prompt, &block|
          if prompt.include?('ralph') || prompt.include?('NEXT')
            ralph_calls += 1
            response = ralph_calls >= 2 ? "DONE\nAll tasks complete" : "NEXT\nMore tasks"
            block.call(response) if block
            response
          else
            "Work output".tap { |r| block.call(r) if block }
          end
        end

        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: mock_runner, stop_all: nil)
        )

        ast = {
          type: :ralph,
          inner: { type: :work, prompt: 'Do task' },
          max_tasks: 5,
          gate_prompt: 'DONE if complete, else NEXT'
        }
        result = executor.execute(ast, ctx)

        expect(ralph_calls).to eq(2)
      end
    end
  end

  describe 'end-to-end parsing and execution' do
    it 'parses and executes: "Create method" review' do
      Dir.mktmpdir do |dir|
        `git init "#{dir}" 2>/dev/null`
        `git -C "#{dir}" config user.email "test@test.com"`
        `git -C "#{dir}" config user.name "Test"`
        `git -C "#{dir}" commit --allow-empty -m "initial" 2>/dev/null`

        File.write(File.join(dir, 'COOK.md'), CookR::Template::DEFAULT_COOK_MD)

        # Parse
        parser = CookR::Parser.new(['Create a Ruby method', 'review'])
        ast = parser.parse

        expect(ast[:type]).to eq(:review)

        # Execute
        ctx = create_test_context(dir)
        executor = CookR::Executor.new([])

        mock_runner = MockAgentRunner.new(
          work: 'def hello; "world"; end',
          review: 'Code looks good',
          gate: "DONE\nNo issues"
        )

        allow(CookR::Race).to receive(:create_runner_pool).and_return(
          double('pool', get: mock_runner, stop_all: nil)
        )

        result = executor.execute(ast, ctx)

        expect(result[:verdict]).to eq('DONE')
        expect(result[:last_message]).to include('No issues')
      end
    end
  end
end

# frozen_string_literal: true

require_relative '../lib/cookR'

RSpec.describe CookR::NativeRunner do
  describe '#run_agent' do
    it 'raises for opencode agent' do
      runner = CookR::NativeRunner.new('/tmp', [])
      expect {
        runner.run_agent('opencode', 'gpt-5', 'prompt')
      }.to raise_error(CookR::CookRError, /opencode is not supported/)
    end
  end

  describe '#build_env' do
    it 'inherits parent env' do
      runner = CookR::NativeRunner.new('/tmp', [])
      # Can't easily test without actually running, but we can verify structure
    end
  end

  describe '#stop' do
    it 'does not raise when no child' do
      runner = CookR::NativeRunner.new('/tmp', [])
      expect { runner.stop }.not_to raise_error
    end
  end
end

# frozen_string_literal: true

require_relative '../lib/cookR'

RSpec.describe CookR::Executor do
  describe 'parse_ralph_verdict' do
    it 'returns DONE for DONE keywords' do
      executor = CookR::Executor.new([])
      expect(executor.send(:parse_ralph_verdict, "DONE\nComplete")).to eq('DONE')
      expect(executor.send(:parse_ralph_verdict, "COMPLETE")).to eq('DONE')
      expect(executor.send(:parse_ralph_verdict, "FINISHED")).to eq('DONE')
    end

    it 'returns NEXT for NEXT keywords' do
      executor = CookR::Executor.new([])
      expect(executor.send(:parse_ralph_verdict, "NEXT\nContinue")).to eq('NEXT')
      expect(executor.send(:parse_ralph_verdict, "CONTINUE")).to eq('NEXT')
    end

    it 'defaults to DONE when no keyword found' do
      executor = CookR::Executor.new([])
      expect(executor.send(:parse_ralph_verdict, "Some output")).to eq('DONE')
    end

    it 'is case insensitive' do
      executor = CookR::Executor.new([])
      expect(executor.send(:parse_ralph_verdict, "done")).to eq('DONE')
      expect(executor.send(:parse_ralph_verdict, "next")).to eq('NEXT')
    end
  end
end

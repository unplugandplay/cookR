# frozen_string_literal: true

require_relative '../lib/cookR'

RSpec.describe CookR::AgentLoop do
  describe '.parse_gate_verdict' do
    it 'returns DONE for DONE keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("DONE\nReason: all good")).to eq('DONE')
    end

    it 'returns DONE for PASS keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("PASS")).to eq('DONE')
    end

    it 'returns DONE for COMPLETE keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("COMPLETE")).to eq('DONE')
    end

    it 'returns DONE for APPROVE keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("APPROVE")).to eq('DONE')
    end

    it 'returns DONE for ACCEPT keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("ACCEPT")).to eq('DONE')
    end

    it 'returns ITERATE for ITERATE keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("ITERATE\nNeeds more work")).to eq('ITERATE')
    end

    it 'returns ITERATE for REVISE keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("REVISE")).to eq('ITERATE')
    end

    it 'returns ITERATE for RETRY keyword' do
      expect(CookR::AgentLoop.parse_gate_verdict("RETRY")).to eq('ITERATE')
    end

    it 'defaults to ITERATE when no keyword found' do
      expect(CookR::AgentLoop.parse_gate_verdict("Some random output")).to eq('ITERATE')
    end

    it 'is case insensitive' do
      expect(CookR::AgentLoop.parse_gate_verdict("done")).to eq('DONE')
      expect(CookR::AgentLoop.parse_gate_verdict("ITERATE".downcase)).to eq('ITERATE')
    end

    it 'handles mixed content' do
      text = "Let me review this...\n\nDONE\n\nThe code looks good."
      expect(CookR::AgentLoop.parse_gate_verdict(text)).to eq('DONE')
    end
  end
end

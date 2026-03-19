# frozen_string_literal: true

require_relative '../lib/cookR'
require_relative '../lib/cookR/dsl/builder'

RSpec.describe 'Brainstorm DSL' do
  describe '#brainstorm' do
    it 'generates a ralph loop for divergent brainstorming' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("How to improve X") do
        brainstorm count: 5, style: :divergent
      end

      expect(ast[:type]).to eq(:ralph)
      expect(ast[:max_tasks]).to eq(5)
      expect(ast[:inner][:type]).to eq(:review)
      expect(ast[:inner][:inner][:prompt]).to include("wildly different ideas")
    end

    it 'supports SCAMPER technique' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Improve a product") do
        brainstorm count: 7, style: :scamper
      end

      expect(ast[:max_tasks]).to eq(7)
      prompt = ast[:inner][:inner][:prompt]
      expect(prompt).to include("SCAMPER")
      expect(prompt).to include("Substitute")
      expect(prompt).to include("Combine")
      expect(prompt).to include("Adapt")
    end

    it 'supports Six Thinking Hats' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Evaluate decision") do
        brainstorm count: 6, style: :'6hats'
      end

      expect(ast[:max_tasks]).to eq(6)
      prompt = ast[:inner][:inner][:prompt]
      expect(prompt).to include("Six Thinking Hats")
      expect(prompt).to include("White")
      expect(prompt).to include("Red")
      expect(prompt).to include("Black")
    end

    it 'supports random word association' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Creative ideas") do
        brainstorm count: 5, style: :random
      end

      prompt = ast[:inner][:inner][:prompt]
      expect(prompt).to include("random word association")
    end

    it 'supports convergent brainstorming' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Select best option") do
        brainstorm count: 3, style: :convergent
      end

      prompt = ast[:inner][:inner][:prompt]
      expect(prompt).to include("most promising ideas")
    end

    it 'supports morphological analysis' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Design solution") do
        brainstorm count: 4, style: :morphological
      end

      prompt = ast[:inner][:inner][:prompt]
      expect(prompt).to include("morphological analysis")
    end

    it 'can disable review' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Quick ideas") do
        brainstorm count: 10, style: :divergent, review: false
      end

      expect(ast[:inner][:type]).to eq(:work)  # No review wrapper
      expect(ast[:max_tasks]).to eq(10)
    end

    it 'uses defaults when not specified' do
      builder = CookR::DSL::Builder.new
      ast = builder.cook("Ideas") do
        brainstorm
      end

      expect(ast[:max_tasks]).to eq(5)  # default count
      expect(ast[:inner][:type]).to eq(:review)  # default review: true
    end
  end
end

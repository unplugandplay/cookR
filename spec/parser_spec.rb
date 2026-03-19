# frozen_string_literal: true

require_relative '../lib/cookR'

RSpec.describe CookR::Parser do
  describe '#parse' do
    context 'basic work' do
      it 'parses simple work' do
        parser = CookR::Parser.new(['Implement dark mode'])
        ast = parser.parse
        expect(ast[:type]).to eq(:work)
        expect(ast[:prompt]).to eq('Implement dark mode')
      end

      it 'parses work with quotes' do
        parser = CookR::Parser.new(['"Implement dark mode"'])
        ast = parser.parse
        expect(ast[:type]).to eq(:work)
        expect(ast[:prompt]).to eq('"Implement dark mode"')
      end
    end

    context 'review loops' do
      it 'parses work with review keyword' do
        parser = CookR::Parser.new(['Implement dark mode', 'review'])
        ast = parser.parse
        expect(ast[:type]).to eq(:review)
        expect(ast[:inner][:type]).to eq(:work)
        expect(ast[:max_iterations]).to eq(3)
        expect(ast[:review_prompt]).to be_nil
      end

      it 'parses work with custom review prompts' do
        parser = CookR::Parser.new(['Implement dark mode', 'Review for bugs', 'DONE if clean'])
        ast = parser.parse
        expect(ast[:type]).to eq(:review)
        expect(ast[:review_prompt]).to eq('Review for bugs')
        expect(ast[:gate_prompt]).to eq('DONE if clean')
      end

      it 'parses work with review, gate, and iterate prompts' do
        parser = CookR::Parser.new(['Implement dark mode', 'Check for bugs', 'Gate check', 'Fix issues'])
        ast = parser.parse
        expect(ast[:type]).to eq(:review)
        expect(ast[:review_prompt]).to eq('Check for bugs')
        expect(ast[:gate_prompt]).to eq('Gate check')
        expect(ast[:iterate_prompt]).to eq('Fix issues')
      end

      it 'parses explicit review with prompts' do
        parser = CookR::Parser.new(['Implement dark mode', 'review', 'Custom review', 'Custom gate'])
        ast = parser.parse
        expect(ast[:type]).to eq(:review)
        expect(ast[:review_prompt]).to eq('Custom review')
        expect(ast[:gate_prompt]).to eq('Custom gate')
      end
    end

    context 'repeat operations' do
      it 'parses work with repeat xN' do
        parser = CookR::Parser.new(['Refactor code', 'x3'])
        ast = parser.parse
        expect(ast[:type]).to eq(:repeat)
        expect(ast[:count]).to eq(3)
        expect(ast[:inner][:type]).to eq(:work)
      end

      it 'parses work with repeat keyword' do
        parser = CookR::Parser.new(['Refactor code', 'repeat', '5'])
        ast = parser.parse
        expect(ast[:type]).to eq(:repeat)
        expect(ast[:count]).to eq(5)
      end

      it 'parses x1 as no-op (does not wrap)' do
        parser = CookR::Parser.new(['Refactor code', 'x1'])
        ast = parser.parse
        expect(ast[:type]).to eq(:work)
      end

      it 'parses nested repeat' do
        parser = CookR::Parser.new(['Refactor code', 'x3', 'review', 'x2'])
        ast = parser.parse
        expect(ast[:type]).to eq(:repeat)
        expect(ast[:count]).to eq(2)
        expect(ast[:inner][:type]).to eq(:review)
        expect(ast[:inner][:inner][:type]).to eq(:repeat)
        expect(ast[:inner][:inner][:count]).to eq(3)
      end
    end

    context 'ralph loops' do
      it 'parses work with ralph' do
        parser = CookR::Parser.new(['Do next task', 'ralph', 'DONE if complete'])
        ast = parser.parse
        expect(ast[:type]).to eq(:ralph)
        expect(ast[:max_tasks]).to eq(100)
        expect(ast[:gate_prompt]).to eq('DONE if complete')
      end

      it 'parses work with ralph and max tasks' do
        parser = CookR::Parser.new(['Do next task', 'ralph', '5', 'DONE if complete'])
        ast = parser.parse
        expect(ast[:type]).to eq(:ralph)
        expect(ast[:max_tasks]).to eq(5)
      end

      it 'parses work with review and ralph' do
        parser = CookR::Parser.new(['Do next task', 'review', 'ralph', '5', 'DONE if complete'])
        ast = parser.parse
        expect(ast[:type]).to eq(:ralph)
        expect(ast[:inner][:type]).to eq(:review)
      end
    end

    context 'composition - race/versions' do
      it 'parses parallel versions vN' do
        parser = CookR::Parser.new(['Implement feature', 'v3'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(3)
        expect(ast[:resolver]).to eq(:pick)
      end

      it 'parses race keyword' do
        parser = CookR::Parser.new(['Implement feature', 'race', '3'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(3)
      end

      it 'parses v1 as no-op' do
        parser = CookR::Parser.new(['Implement feature', 'v1'])
        ast = parser.parse
        expect(ast[:type]).to eq(:work)
      end

      it 'parses with pick resolver and criteria' do
        parser = CookR::Parser.new(['Implement feature', 'v3', 'pick', 'cleanest'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:resolver]).to eq(:pick)
        expect(ast[:criteria]).to eq('cleanest')
      end

      it 'parses with merge resolver' do
        parser = CookR::Parser.new(['Implement feature', 'v2', 'merge', 'best of both'])
        ast = parser.parse
        expect(ast[:resolver]).to eq(:merge)
      end

      it 'parses with compare resolver' do
        parser = CookR::Parser.new(['Implement feature', 'v2', 'compare'])
        ast = parser.parse
        expect(ast[:resolver]).to eq(:compare)
        expect(ast[:criteria]).to be_nil
      end

      it 'parses implicit pick with criteria' do
        parser = CookR::Parser.new(['Implement feature', 'v3', 'best implementation'])
        ast = parser.parse
        expect(ast[:resolver]).to eq(:pick)
        expect(ast[:criteria]).to eq('best implementation')
      end

      it 'parses second-level composition' do
        parser = CookR::Parser.new(['Implement feature', 'vs', 'Alternative', 'v2'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(2)
      end
    end

    context 'composition - vs mode' do
      it 'parses vs with two branches' do
        parser = CookR::Parser.new(['Approach A', 'vs', 'Approach B'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(2)
        expect(ast[:resolver]).to eq(:pick)
      end

      it 'parses vs with three branches' do
        parser = CookR::Parser.new(['A', 'vs', 'B', 'vs', 'C'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(3)
      end

      it 'parses vs with merge resolver' do
        parser = CookR::Parser.new(['Approach A', 'vs', 'Approach B', 'merge', 'best of both'])
        ast = parser.parse
        expect(ast[:resolver]).to eq(:merge)
        expect(ast[:criteria]).to eq('best of both')
      end

      it 'parses complex vs with repeats' do
        parser = CookR::Parser.new(['Build React', 'x3', 'vs', 'Build Vue', 'x5', 'pick', 'best'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches].length).to eq(2)
        expect(ast[:branches][0][:type]).to eq(:repeat)
        expect(ast[:branches][0][:count]).to eq(3)
        expect(ast[:branches][1][:count]).to eq(5)
      end
    end

    context 'complex nesting' do
      it 'parses work x3 review x3' do
        parser = CookR::Parser.new(['Implement', 'x3', 'review', 'x3'])
        ast = parser.parse
        expect(ast[:type]).to eq(:repeat)
        expect(ast[:count]).to eq(3)
        expect(ast[:inner][:type]).to eq(:review)
        expect(ast[:inner][:inner][:type]).to eq(:repeat)
      end

      it 'parses work review ralph v3' do
        parser = CookR::Parser.new(['Task', 'review', 'ralph', '5', 'gate', 'v3'])
        ast = parser.parse
        expect(ast[:type]).to eq(:composition)
        expect(ast[:branches][0][:type]).to eq(:ralph)
      end
    end

    context 'error cases' do
      it 'raises on empty args' do
        parser = CookR::Parser.new([])
        expect { parser.parse }.to raise_error(CookR::CookRError, /Work prompt is required/)
      end

      it 'raises when work is a reserved keyword' do
        parser = CookR::Parser.new(['review'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /Work prompt is required/)
      end

      it 'raises when work is a bare number' do
        parser = CookR::Parser.new(['123'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /Work prompt is required/)
      end

      it 'raises on repeat without number' do
        parser = CookR::Parser.new(['work', 'repeat'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /repeat requires a number/)
      end

      it 'raises on race without number' do
        parser = CookR::Parser.new(['work', 'race'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /race requires a number/)
      end

      it 'raises on ralph without gate prompt' do
        parser = CookR::Parser.new(['work', 'ralph'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /ralph requires a gate prompt/)
      end

      it 'raises on vs with empty branch' do
        parser = CookR::Parser.new(['vs', 'work'])
        expect { parser.parse }.to raise_error(CookR::CookRError, /Empty branch before/)
      end
    end
  end

  describe 'flags' do
    it 'parses --work override' do
      parser = CookR::Parser.new(['--work', 'Override prompt'])
      expect(parser.parsed_flags[:work]).to eq('Override prompt')
    end

    it 'parses --agent' do
      parser = CookR::Parser.new(['--agent', 'codex', 'work'])
      expect(parser.parsed_flags[:agent]).to eq('codex')
    end

    it 'parses --model' do
      parser = CookR::Parser.new(['--model', 'gpt-4', 'work'])
      expect(parser.parsed_flags[:model]).to eq('gpt-4')
    end

    it 'parses --max-iterations' do
      parser = CookR::Parser.new(['--max-iterations', '5', 'work'])
      expect(parser.parsed_flags[:max_iterations]).to eq(5)
    end

    it 'parses --sandbox' do
      parser = CookR::Parser.new(['--sandbox', 'docker', 'work'])
      expect(parser.parsed_flags[:sandbox]).to eq('docker')
    end

    it 'parses --hide-request' do
      parser = CookR::Parser.new(['--hide-request', 'work'])
      expect(parser.parsed_flags[:show_request]).to eq(false)
    end

    it 'parses --work-agent override' do
      parser = CookR::Parser.new(['--work-agent', 'codex', 'work'])
      expect(parser.parsed_flags[:work_agent]).to eq('codex')
    end

    it 'parses --review-model override' do
      parser = CookR::Parser.new(['--review-model', 'opus', 'work'])
      expect(parser.parsed_flags[:review_model]).to eq('opus')
    end

    it 'parses flag with equals syntax' do
      parser = CookR::Parser.new(['--agent=codex', 'work'])
      expect(parser.parsed_flags[:agent]).to eq('codex')
    end

    it 'defaults show_request to true' do
      parser = CookR::Parser.new(['work'])
      expect(parser.parsed_flags[:show_request]).to eq(true)
    end
  end
end

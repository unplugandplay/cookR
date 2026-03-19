# frozen_string_literal: true

require_relative '../lib/cookR'

RSpec.describe CookR::Template do
  describe '.render_template' do
    it 'renders basic template' do
      template = 'Step: <%= step %>, Task: <%= prompt %>'
      ctx = {
        step: 'work',
        prompt: 'Implement feature',
        last_message: '',
        iteration: 1,
        max_iterations: 3,
        log_file: '/path/to/log.md'
      }
      result = CookR::Template.render_template(template, ctx)
      expect(result).to eq('Step: work, Task: Implement feature')
    end

    it 'renders with last_message' do
      template = "Previous: <%= last_message %>"
      ctx = {
        step: 'review',
        prompt: 'Review code',
        last_message: 'Some previous output',
        iteration: 2,
        max_iterations: 3,
        log_file: '/path/to/log.md'
      }
      result = CookR::Template.render_template(template, ctx)
      expect(result).to include('Previous: Some previous output')
    end

    it 'renders DEFAULT_COOK_MD' do
      ctx = {
        step: 'work',
        prompt: 'Test task',
        last_message: '',
        iteration: 1,
        max_iterations: 3,
        log_file: '/tmp/test.md'
      }
      result = CookR::Template.render_template(CookR::Template::DEFAULT_COOK_MD, ctx)
      expect(result).to include('Step: **work**')
      expect(result).to include('Iteration: 1/3')
      expect(result).to include('Test task')
      expect(result).to include('/tmp/test.md')
    end

    it 'handles all template variables' do
      template = <<~TEMPLATE
        step: <%= step %>
        prompt: <%= prompt %>
        last_message: <%= last_message %>
        iteration: <%= iteration %>
        max_iterations: <%= max_iterations %>
        log_file: <%= log_file %>
        ralph_iteration: <%= ralph_iteration %>
        max_ralph: <%= max_ralph %>
        repeat_pass: <%= repeat_pass %>
        max_repeat_passes: <%= max_repeat_passes %>
      TEMPLATE

      ctx = {
        step: 'ralph',
        prompt: 'Gate check',
        last_message: 'Done with task',
        iteration: 2,
        max_iterations: 5,
        log_file: '/tmp/log.md',
        ralph_iteration: 3,
        max_ralph: 10,
        repeat_pass: 2,
        max_repeat_passes: 4
      }

      result = CookR::Template.render_template(template, ctx)
      expect(result).to include('step: ralph')
      expect(result).to include('prompt: Gate check')
      expect(result).to include('last_message: Done with task')
      expect(result).to include('iteration: 2')
      expect(result).to include('max_iterations: 5')
      expect(result).to include('log_file: /tmp/log.md')
      expect(result).to include('ralph_iteration: 3')
      expect(result).to include('max_ralph: 10')
      expect(result).to include('repeat_pass: 2')
      expect(result).to include('max_repeat_passes: 4')
    end

    it 'raises on template error' do
      template = '<%= undefined_method %>'
      ctx = { step: 'work', prompt: 'test', last_message: '', iteration: 1, max_iterations: 1, log_file: '' }
      expect { CookR::Template.render_template(template, ctx) }.to raise_error(CookR::CookRError, /Template error/)
    end
  end

  describe '.load_cook_md' do
    it 'returns DEFAULT_COOK_MD when file does not exist' do
      Dir.mktmpdir do |dir|
        result = CookR::Template.load_cook_md(dir)
        expect(result).to eq(CookR::Template::DEFAULT_COOK_MD)
      end
    end

    it 'reads COOK.md when file exists' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'COOK.md'), '# Custom COOK.md')
        result = CookR::Template.load_cook_md(dir)
        expect(result).to eq('# Custom COOK.md')
      end
    end
  end
end

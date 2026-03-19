# frozen_string_literal: true

require 'tempfile'
require_relative '../lib/cookR'

RSpec.describe CookR::Logger do
  describe '.create_session_log' do
    it 'creates a log file with timestamp' do
      Dir.mktmpdir do |dir|
        log_file = CookR::Logger.create_session_log(dir)
        expect(File.exist?(log_file)).to be true
        expect(File.basename(log_file)).to match(/^\d{4}-\d{2}-\d{2}-\d{6}\.md$/)
      end
    end

    it 'creates the logs directory' do
      Dir.mktmpdir do |dir|
        CookR::Logger.create_session_log(dir)
        expect(File.directory?(File.join(dir, '.cook', 'logs'))).to be true
      end
    end
  end

  describe '.append_to_log' do
    it 'appends formatted content to log' do
      Dir.mktmpdir do |dir|
        log_file = File.join(dir, 'test.md')
        File.write(log_file, '')

        CookR::Logger.append_to_log(log_file, 'work', 1, 'Output content')
        content = File.read(log_file)

        expect(content).to include('## [work 1]')
        expect(content).to include('Output content')
        expect(content).to include('---')
      end
    end

    it 'appends multiple entries' do
      Dir.mktmpdir do |dir|
        log_file = File.join(dir, 'test.md')
        File.write(log_file, '')

        CookR::Logger.append_to_log(log_file, 'work', 1, 'First output')
        CookR::Logger.append_to_log(log_file, 'review', 1, 'Second output')

        content = File.read(log_file)
        expect(content.scan(/## \[/).length).to eq(2)
      end
    end
  end

  describe '.local_timestamp' do
    it 'formats file timestamp' do
      ts = CookR::Logger.local_timestamp(:file)
      expect(ts).to match(/^\d{4}-\d{2}-\d{2}-\d{6}$/)
    end

    it 'formats log timestamp' do
      ts = CookR::Logger.local_timestamp(:log)
      expect(ts).to match(/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/)
    end
  end

  describe 'log methods output' do
    it 'log_phase outputs correctly' do
      expect { CookR::Logger.log_phase('Test Phase') }.to output(/Test Phase/).to_stdout
    end

    it 'log_step outputs correctly' do
      expect { CookR::Logger.log_step('Test Step') }.to output(/▸ Test Step/).to_stdout
    end

    it 'log_ok outputs correctly' do
      expect { CookR::Logger.log_ok('Test OK') }.to output(/✓ Test OK/).to_stdout
    end

    it 'log_warn outputs correctly' do
      expect { CookR::Logger.log_warn('Test Warn') }.to output(/⚠ Test Warn/).to_stdout
    end

    it 'log_err outputs correctly' do
      expect { CookR::Logger.log_err('Test Error') }.to output(/✗ Test Error/).to_stdout
    end
  end
end

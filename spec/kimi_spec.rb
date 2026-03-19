# frozen_string_literal: true

require 'tempfile'
require_relative '../lib/cookR'
require_relative '../lib/cookR/cli'

RSpec.describe 'Kimi Code Support' do
  describe 'Agent validation' do
    it 'includes kimi in VALID_AGENTS' do
      expect(CookR::Config::VALID_AGENTS).to include('kimi')
    end
  end

  describe 'Default model' do
    it 'returns kimi-k2-0711-preview for kimi agent' do
      # Test via CLI default_model_for_agent logic
      cli = CookR::CLI.new
      model = cli.send(:default_model_for_agent, 'kimi')
      expect(model).to eq('kimi-k2-0711-preview')
    end
  end

  describe 'Kimi auth check' do
    it 'detects kimi config.toml' do
      Dir.mktmpdir do |home|
        FileUtils.mkdir_p(File.join(home, '.kimi'))
        File.write(File.join(home, '.kimi', 'config.toml'), '[auth]')
        
        allow(Dir).to receive(:home).and_return(home)
        
        cli = CookR::CLI.new
        result = cli.send(:check_kimi_auth, { env: [] })
        expect(result[:ok]).to be true
        expect(result[:msg]).to include('config.toml')
      end
    end

    it 'detects kimi credentials file' do
      Dir.mktmpdir do |home|
        FileUtils.mkdir_p(File.join(home, '.kimi'))
        File.write(File.join(home, '.kimi', 'credentials'), 'secret')
        
        allow(Dir).to receive(:home).and_return(home)
        
        cli = CookR::CLI.new
        result = cli.send(:check_kimi_auth, { env: [] })
        expect(result[:ok]).to be true
        expect(result[:msg]).to include('credentials')
      end
    end

    it 'detects KIMI_API_KEY env var' do
      Dir.mktmpdir do |home|
        allow(Dir).to receive(:home).and_return(home)
        allow(ENV).to receive(:[]).with('KIMI_API_KEY').and_return('secret123')
        
        cli = CookR::CLI.new
        result = cli.send(:check_kimi_auth, { env: ['KIMI_API_KEY'] })
        expect(result[:ok]).to be true
        expect(result[:msg]).to include('KIMI_API_KEY')
      end
    end

    it 'warns about missing KIMI_API_KEY in config' do
      Dir.mktmpdir do |home|
        allow(Dir).to receive(:home).and_return(home)
        allow(ENV).to receive(:[]).with('KIMI_API_KEY').and_return('secret123')
        
        cli = CookR::CLI.new
        result = cli.send(:check_kimi_auth, { env: [] })
        expect(result[:ok]).to be false
        expect(result[:msg]).to include('missing from .cook/config.json')
      end
    end

    it 'fails when no auth found' do
      Dir.mktmpdir do |home|
        allow(Dir).to receive(:home).and_return(home)
        allow(ENV).to receive(:[]).with('KIMI_API_KEY').and_return(nil)
        
        cli = CookR::CLI.new
        result = cli.send(:check_kimi_auth, { env: [] })
        expect(result[:ok]).to be false
        expect(result[:msg]).to include('no credentials detected')
      end
    end
  end

  describe 'NativeRunner command building' do
    it 'builds correct kimi command' do
      runner = CookR::NativeRunner.new('/tmp', [])
      cmd, args = runner.send(:build_command, 'kimi', 'kimi-k2-0711-preview')
      
      expect(cmd).to eq('kimi')
      expect(args).to include('--model')
      expect(args).to include('kimi-k2-0711-preview')
      expect(args).to include('--print')
      expect(args).to include('--yolo')
      expect(args).to include('--prompt')
    end
  end

  describe 'Config defaults' do
    it 'includes KIMI_API_KEY in default env' do
      expect(CookR::Config::DEFAULTS[:env]).to include('KIMI_API_KEY')
    end
  end
end

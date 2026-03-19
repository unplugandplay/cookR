# frozen_string_literal: true

require 'tempfile'
require_relative '../lib/cookR'

RSpec.describe CookR::Config do
  describe '.load' do
    it 'returns defaults when no config file exists' do
      Dir.mktmpdir do |dir|
        config = CookR::Config.load(dir)
        expect(config[:sandbox]).to eq('agent')
        expect(config[:agent]).to eq('claude')
        expect(config[:animation]).to eq('strip')
        expect(config[:steps].keys).to contain_exactly(:work, :review, :gate, :iterate, :ralph)
      end
    end

    it 'loads custom agent' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"agent": "codex"}')
        config = CookR::Config.load(dir)
        expect(config[:agent]).to eq('codex')
      end
    end

    it 'loads custom model' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"model": "gpt-5"}')
        config = CookR::Config.load(dir)
        expect(config[:model]).to eq('gpt-5')
      end
    end

    it 'loads custom sandbox' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"sandbox": "docker"}')
        config = CookR::Config.load(dir)
        expect(config[:sandbox]).to eq('docker')
      end
    end

    it 'converts sandbox: "none" to "agent"' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"sandbox": "none"}')
        config = CookR::Config.load(dir)
        expect(config[:sandbox]).to eq('agent')
      end
    end

    it 'loads step-specific config' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        config_json = {
          steps: {
            work: { agent: 'codex', model: 'gpt-5-codex' },
            review: { agent: 'claude', model: 'opus' }
          }
        }.to_json
        File.write(File.join(dir, '.cook', 'config.json'), config_json)
        config = CookR::Config.load(dir)
        expect(config[:steps][:work][:agent]).to eq('codex')
        expect(config[:steps][:work][:model]).to eq('gpt-5-codex')
        expect(config[:steps][:review][:agent]).to eq('claude')
        expect(config[:steps][:review][:model]).to eq('opus')
      end
    end

    it 'merges env vars with defaults' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"env": ["CUSTOM_VAR"]}')
        config = CookR::Config.load(dir)
        expect(config[:env]).to include('CLAUDE_CODE_OAUTH_TOKEN')
        expect(config[:env]).to include('CUSTOM_VAR')
      end
    end

    it 'removes duplicate env vars' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"env": ["CLAUDE_CODE_OAUTH_TOKEN", "CUSTOM"]}')
        config = CookR::Config.load(dir)
        expect(config[:env].count('CLAUDE_CODE_OAUTH_TOKEN')).to eq(1)
      end
    end

    it 'ignores invalid animation style' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"animation": "invalid"}')
        config = CookR::Config.load(dir)
        expect(config[:animation]).to eq('strip')
      end
    end

    it 'ignores invalid agent' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), '{"agent": "invalid"}')
        config = CookR::Config.load(dir)
        expect(config[:agent]).to eq('claude')
      end
    end

    it 'returns defaults on malformed JSON' do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, '.cook'))
        File.write(File.join(dir, '.cook', 'config.json'), 'not valid json')
        config = CookR::Config.load(dir)
        expect(config[:agent]).to eq('claude')
      end
    end
  end

  describe '.parse_step_config' do
    it 'returns empty hash for nil' do
      result = CookR::Config.parse_step_config(nil)
      expect(result).to eq({})
    end

    it 'returns empty hash for non-hash' do
      result = CookR::Config.parse_step_config('string')
      expect(result).to eq({})
    end

    it 'parses valid step config' do
      result = CookR::Config.parse_step_config({ agent: 'codex', model: 'gpt-4', sandbox: 'docker' })
      expect(result[:agent]).to eq('codex')
      expect(result[:model]).to eq('gpt-4')
      expect(result[:sandbox]).to eq('docker')
    end

    it 'ignores invalid agent' do
      result = CookR::Config.parse_step_config({ agent: 'invalid' })
      expect(result[:agent]).to be_nil
    end

    it 'ignores empty model' do
      result = CookR::Config.parse_step_config({ model: '   ' })
      expect(result[:model]).to be_nil
    end
  end
end

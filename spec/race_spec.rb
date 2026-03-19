# frozen_string_literal: true

require 'tempfile'
require_relative '../lib/cookR'

RSpec.describe CookR::Race do
  describe '.session_id' do
    it 'generates a timestamp-based ID' do
      id = CookR::Race.session_id
      expect(id).to match(/^\d{8}-\d{6}-[a-z0-9]{4}$/)
    end

    it 'generates unique IDs' do
      ids = 10.times.map { CookR::Race.session_id }
      expect(ids.uniq.length).to eq(10)
    end
  end

  describe '.build_judge_prompt' do
    it 'builds prompt with default criteria' do
      results = [
        { index: 1, status: :done, log_file: '/tmp/1.md', worktree_path: '/tmp/wt1', branch_name: 'cook-1' },
        { index: 2, status: :done, log_file: '/tmp/2.md', worktree_path: '/tmp/wt2', branch_name: 'cook-2' }
      ]
      
      Dir.mktmpdir do |dir|
        File.write('/tmp/1.md', 'Log 1 content')
        File.write('/tmp/2.md', 'Log 2 content')
        prompt = CookR::Race.build_judge_prompt(results)
        expect(prompt).to include('You are judging multiple parallel implementations')
        expect(prompt).to include('--- Run 1 Log ---')
        expect(prompt).to include('--- Run 2 Log ---')
        expect(prompt).to include('Log 1 content')
        expect(prompt).to include('Log 2 content')
      end
    ensure
      FileUtils.rm_f('/tmp/1.md')
      FileUtils.rm_f('/tmp/2.md')
    end

    it 'includes custom criteria' do
      results = [
        { index: 1, status: :done, log_file: '/tmp/1.md', worktree_path: '/tmp/wt1', branch_name: 'cook-1' }
      ]
      
      Dir.mktmpdir do |dir|
        File.write('/tmp/1.md', 'Log 1')
        prompt = CookR::Race.build_judge_prompt(results, 'fewest lines of code')
        expect(prompt).to include('Additional criteria: fewest lines of code')
      end
    ensure
      FileUtils.rm_f('/tmp/1.md')
    end

    it 'filters out failed runs' do
      results = [
        { index: 1, status: :error, log_file: '/tmp/1.md', worktree_path: '/tmp/wt1', branch_name: 'cook-1' },
        { index: 2, status: :done, log_file: '/tmp/2.md', worktree_path: '/tmp/wt2', branch_name: 'cook-2' }
      ]
      
      Dir.mktmpdir do |dir|
        File.write('/tmp/2.md', 'Log 2')
        prompt = CookR::Race.build_judge_prompt(results)
        expect(prompt).not_to include('--- Run 1 Log ---')
        expect(prompt).to include('--- Run 2 Log ---')
      end
    ensure
      FileUtils.rm_f('/tmp/2.md')
    end

    it 'handles missing log files' do
      results = [
        { index: 1, status: :done, log_file: '/nonexistent.log', worktree_path: '/tmp/wt1', branch_name: 'cook-1' }
      ]
      
      prompt = CookR::Race.build_judge_prompt(results)
      expect(prompt).to include('(no log)')
    end
  end

  describe '.parse_judge_verdict' do
    it 'parses PICK N format' do
      expect(CookR::Race.parse_judge_verdict("PICK 1\nReason: best", 3)).to eq(1)
      expect(CookR::Race.parse_judge_verdict("PICK 2\nReason: best", 3)).to eq(2)
      expect(CookR::Race.parse_judge_verdict("PICK 3\nReason: best", 3)).to eq(3)
    end

    it 'is case insensitive' do
      expect(CookR::Race.parse_judge_verdict("pick 1", 3)).to eq(1)
      expect(CookR::Race.parse_judge_verdict("Pick 2", 3)).to eq(2)
    end

    it 'ignores out of range picks' do
      expect(CookR::Race.parse_judge_verdict("PICK 0", 3)).to be_nil
      expect(CookR::Race.parse_judge_verdict("PICK 4", 3)).to be_nil
      expect(CookR::Race.parse_judge_verdict("PICK 99", 3)).to be_nil
    end

    it 'returns nil when no PICK found' do
      expect(CookR::Race.parse_judge_verdict("No clear winner", 3)).to be_nil
    end

    it 'handles empty output' do
      expect(CookR::Race.parse_judge_verdict("", 3)).to be_nil
    end
  end

  describe '.create_worktree' do
    it 'creates a worktree and copies config files' do
      Dir.mktmpdir do |project_root|
        # Initialize git repo
        `git init "#{project_root}" 2>/dev/null`
        `git -C "#{project_root}" config user.email "test@test.com"`
        `git -C "#{project_root}" config user.name "Test"`
        `git -C "#{project_root}" commit --allow-empty -m "initial" 2>/dev/null`

        # Create config files
        FileUtils.mkdir_p(File.join(project_root, '.cook'))
        File.write(File.join(project_root, '.cook', 'config.json'), '{"agent": "claude"}')
        File.write(File.join(project_root, 'COOK.md'), '# Test')

        worktree_path = File.join(project_root, '.cook', 'race', 'test-session', 'run-1')
        result = CookR::Race.create_worktree(project_root, worktree_path, 'cook-test-1')

        expect(result[:worktree_path]).to eq(worktree_path)
        expect(result[:branch_name]).to eq('cook-test-1')
        expect(File.directory?(worktree_path)).to be true
        expect(File.exist?(File.join(worktree_path, '.cook', 'config.json'))).to be true
        expect(File.exist?(File.join(worktree_path, 'COOK.md'))).to be true
      end
    end
  end

  describe '.remove_worktree' do
    it 'removes worktree and branch' do
      Dir.mktmpdir do |project_root|
        `git init "#{project_root}" 2>/dev/null`
        `git -C "#{project_root}" config user.email "test@test.com"`
        `git -C "#{project_root}" config user.name "Test"`
        `git -C "#{project_root}" commit --allow-empty -m "initial" 2>/dev/null`

        worktree_path = File.join(project_root, '.cook', 'race', 'test', 'run-1')
        CookR::Race.create_worktree(project_root, worktree_path, 'cook-test')

        expect(File.directory?(worktree_path)).to be true

        CookR::Race.remove_worktree(project_root, worktree_path, 'cook-test')

        expect(File.directory?(worktree_path)).to be false
      end
    end
  end

  describe '.cleanup_session_dir' do
    it 'removes session directory' do
      Dir.mktmpdir do |project_root|
        session_dir = File.join(project_root, '.cook', 'race', 'test-session')
        FileUtils.mkdir_p(session_dir)
        File.write(File.join(session_dir, 'file.txt'), 'test')

        CookR::Race.cleanup_session_dir(project_root, 'test-session')

        expect(File.directory?(session_dir)).to be false
      end
    end
  end
end

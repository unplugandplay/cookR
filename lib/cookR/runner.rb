# frozen_string_literal: true

module CookR
  class RunnerPool
    def initialize(&factory)
      @factory = factory
      @runners = {}
    end

    def get(mode)
      @runners[mode] ||= @factory.call(mode)
    end

    def stop_all
      @runners.values.each(&:stop)
    end
  end

  class AgentRunner
    def run_agent(agent, model, prompt)
      raise NotImplementedError
    end

    def stop
      raise NotImplementedError
    end
  end
end

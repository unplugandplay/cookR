# frozen_string_literal: true

module CookR
  class CookRError < StandardError; end
  class ParseError < CookRError; end
  class ExecutionError < CookRError; end
  class ConfigError < CookRError; end
end

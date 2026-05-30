# lib/mcpizza/executor.rb
require "enclave"
require "json"
require_relative "errors"
require_relative "rest_api_tools"

module Mcpizza
  class Executor
    def initialize(base_url:, auth_token:, timeout:, memory_limit:)
      @base_url     = base_url
      @auth_token   = auth_token
      @timeout      = timeout
      @memory_limit = memory_limit
    end

    def run(code)
      tools = RestApiTools.new(base_url: @base_url, auth_token: @auth_token)
      Enclave.open(tools: tools, timeout: @timeout, memory_limit: @memory_limit) do |enclave|
        result = enclave.eval(code)
        raise ExecutionError, result.error if result.error?
        tools.result_set? ? tools.captured_result : parse_value(result.value)
      end
    rescue Enclave::TimeoutError
      raise ExecutionError, "Execution timed out after #{@timeout} seconds"
    rescue Enclave::MemoryLimitError => e
      raise ExecutionError, "Memory limit exceeded: #{e.message}"
    end

    private

    # result.value is always the MRuby inspect string. Parse it back into a
    # native Ruby type where possible (integers, floats, strings, arrays,
    # booleans, nil). Falls back to the raw string for Ruby-specific syntax
    # such as hashes with => — those are better handled via return_results.
    def parse_value(str)
      return nil if str.nil? || str == "nil"

      JSON.parse(str)
    rescue JSON::ParserError
      str
    end
  end
end

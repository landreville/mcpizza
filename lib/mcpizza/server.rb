# lib/mcpizza/server.rb
require "mcp"
require "json"
require_relative "executor"
require_relative "errors"

module Mcpizza
  module Server
    TOOL_DESCRIPTION = <<~DESC
      Execute Ruby code in a sandboxed MRuby environment to interact with the REST API at %<base_url>s.

      Available functions:

        fetch(path, method: "GET", params: {}, body: nil)
          path   — path relative to the base URL, e.g. "/tasks"
          method — HTTP verb (default "GET")
          params — Hash appended as query string, e.g. {page: 1}
          body   — Hash or String sent as JSON request body
          Returns: {"status" => Integer, "body" => Hash/Array/String, "headers" => Hash}

        return_results(data)
          Sends data back as the tool result. If not called, the last expression is returned.

      Examples:

        # List all tasks
        tasks = fetch("/tasks")["body"]
        return_results(tasks)

        # Create a task
        resp = fetch("/tasks", method: "POST", body: {title: "New task"})
        return_results(resp["body"])

        # Filter open tasks
        tasks = fetch("/tasks")["body"]
        return_results(tasks.select { |t| t["status"] == "open" })

        # Shorthand: non-reserved top-level keys become query params
        fetch("/tasks", page: 1, per_page: 20)["body"]
    DESC

    def self.build
      base_url     = ENV.fetch("MCPIZZA_BASE_URL")
      auth_token   = ENV.fetch("MCPIZZA_AUTH_TOKEN")
      timeout      = Integer(ENV.fetch("MCPIZZA_TIMEOUT",      "10"))
      memory_limit = Integer(ENV.fetch("MCPIZZA_MEMORY_LIMIT", "52428800"))

      executor    = Executor.new(
        base_url:     base_url,
        auth_token:   auth_token,
        timeout:      timeout,
        memory_limit: memory_limit,
      )
      description = format(TOOL_DESCRIPTION, base_url: base_url)

      tool = MCP::Tool.define(
        name:         "execute_rest_command",
        description:  description,
        input_schema: {
          properties: {
            code: { type: "string", description: "Ruby code to run in the MRuby sandbox" },
          },
          required: ["code"],
        },
      ) do |code:, server_context:|
        result = executor.run(code)
        MCP::Tool::Response.new([{ type: "text", text: JSON.generate(result) }])
      rescue ExecutionError => e
        MCP::Tool::Response.new([{ type: "text", text: "Error: #{e.message}" }], error: true)
      end

      MCP::Server.new(name: "mcpizza", version: "0.1.0", tools: [tool])
    end
  end
end

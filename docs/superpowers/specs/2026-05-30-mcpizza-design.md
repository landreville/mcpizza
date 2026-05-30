# mcpizza Design Spec
**Date:** 2026-05-30

## Overview

mcpizza is a generic MCP server that lets an AI agent interact with any REST API by writing Ruby code. The agent passes a block of Ruby to `execute_rest_command`; mcpizza runs it inside an Enclave (MRuby sandbox) where a `fetch` function provides authenticated, URL-restricted HTTP access to a configured target API. The agent never sees credentials. Results come back via `return_results`.

## Architecture

```
Falcon (HTTP/SSE)
  └── config.ru  →  StreamableHTTPTransport (Rack app)
        └── MCP::Server
              └── execute_rest_command tool
                    └── Executor
                          └── Enclave (MRuby sandbox)
                                ├── fetch(path, method:, params:, body:)
                                └── return_results(data)
```

## Components

| File | Responsibility |
|------|----------------|
| `config.ru` | Rack entry point — wires server → transport, run via `falcon serve` |
| `lib/mcpizza/server.rb` | Builds `MCP::Server`, registers `execute_rest_command` tool |
| `lib/mcpizza/executor.rb` | Creates Enclave per request, runs agent code, captures result |
| `lib/mcpizza/rest_api_tools.rb` | Exposes `fetch` and `return_results` as MRuby-callable functions |
| `Gemfile` | Dependencies: `mcp`, `falcon`, `enclave` + `rspec`, `webmock` for tests |

## MCP Tool

**Name:** `execute_rest_command`

**Input schema:**
```json
{
  "type": "object",
  "properties": {
    "code": { "type": "string", "description": "Ruby code to execute in the sandbox" }
  },
  "required": ["code"]
}
```

**Tool description** (shown to agent): rendered at server build time from env vars — includes the resolved `MCPIZZA_BASE_URL` value, documents `fetch` and `return_results` signatures, and gives usage examples. Dynamic so the agent always knows the exact target API.

## Sandbox Interface

Inside the Enclave, the agent's Ruby code has access to two functions:

### `fetch(path, method: "GET", params: {}, body: nil)`

Makes an HTTP request to `MCPIZZA_BASE_URL + path`. Automatically adds the `Authorization: Bearer <MCPIZZA_AUTH_TOKEN>` header. `params` are appended as query string. `body` is JSON-encoded if a Hash/Array.

Returns a Hash:
```ruby
{
  "status"  => 200,
  "body"    => <parsed JSON Hash/Array, or raw String for non-JSON responses>,
  "headers" => { "content-type" => "application/json", ... }
}
```

### `return_results(data)`

Signals the result to return to the agent. `data` must be an Enclave-compatible type (nil, bool, Integer, Float, String, Array, Hash with primitive keys/values). Stores the value on the `RestApiTools` instance and returns it.

**Implicit result fallback:** If the agent never calls `return_results`, the return value of `enclave.eval` (last expression) is used. This allows simple one-liners without an explicit call.

## Configuration

All configuration via environment variables:

| Variable | Required | Description |
|----------|----------|-------------|
| `MCPIZZA_BASE_URL` | Yes | Base URL for all fetch calls, e.g. `https://vikunja.landreville.dev/api/v1` |
| `MCPIZZA_AUTH_TOKEN` | Yes | Sent as `Authorization: Bearer <token>` on every request |
| `MCPIZZA_TIMEOUT` | No | Max seconds for MRuby execution. Default: `10` |
| `MCPIZZA_MEMORY_LIMIT` | No | Max bytes for MRuby heap. Default: `52428800` (50 MB) |

## HTTP Layer

`StreamableHTTPTransport` is a standard Rack app. `config.ru` mounts it directly:

```ruby
require_relative "lib/mcpizza/server"
run MCP::Server::Transports::StreamableHTTPTransport.new(Mcpizza::Server.build)
```

Serve with: `falcon serve --bind http://0.0.0.0:3000`

Falcon runs single-process with async fibers. This satisfies `StreamableHTTPTransport`'s requirement for in-memory session state to live in a single process. `fetch` calls inside tool methods use `Net::HTTP` (stdlib) — blocking within the fiber, acceptable for this use case.

## Data Flow

1. Agent calls `execute_rest_command(code: "...")` via MCP
2. `Server` tool handler reads config from env, instantiates `RestApiTools`
3. `Executor` creates `Enclave.new(tools: rest_api_tools, timeout:, memory_limit:)` and calls `enclave.eval(code)`
4. Agent's Ruby code calls `fetch(...)` → `RestApiTools#fetch` runs in CRuby, makes HTTP request to base URL + path with auth header, returns hash to MRuby
5. Agent's Ruby code calls `return_results(data)` → stored in `@result` on `RestApiTools`
6. After eval, `Executor` returns `@result` if set, otherwise the eval return value
7. `Server` tool handler wraps result as `MCP::Tool::Response` text content (JSON-serialized)

## Error Handling

| Condition | Behavior |
|-----------|----------|
| `Enclave::TimeoutError` | Return MCP error text: `"Execution timed out after N seconds"` |
| `Enclave::MemoryLimitError` | Return MCP error text: `"Memory limit exceeded"` |
| Agent code raises exception | Return MCP error text with exception class and message |
| `fetch` HTTP 4xx/5xx | Returned in response hash (`"status" => 404`); agent code decides how to handle |
| `fetch` network failure | `RestApiTools#fetch` raises; caught by executor; returned as error text |
| Missing env vars at startup | Raise at server build time with a clear message |

## Testing

- **`spec/rest_api_tools_spec.rb`**: stub `Net::HTTP`, verify auth header injection, URL construction, JSON parsing, non-JSON passthrough, network error handling
- **`spec/executor_spec.rb`**: verify `return_results` capture, last-expression fallback, timeout/memory error wrapping, agent exception wrapping
- **`spec/server_spec.rb`**: integration test — call `execute_rest_command` end-to-end with `webmock` stubbing the target API

Test framework: RSpec.

## Security Notes

- The MRuby sandbox has no filesystem, network, or process access — `File`, `ENV`, `system` do not exist inside the enclave
- `fetch` enforces the configured base URL; the agent cannot target arbitrary hosts
- Auth credentials never cross the MRuby boundary; they live only in CRuby
- Resource limits (`timeout`, `memory_limit`) are always set; defaults prevent runaway code
- `RestApiTools#fetch` arguments must be treated as untrusted input — path is concatenated to base URL (no auth bypass possible since the host is fixed, but path traversal to unintended endpoints is possible by design)

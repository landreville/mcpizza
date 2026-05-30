# config.ru
require_relative "lib/mcpizza/server"

run MCP::Server::Transports::StreamableHTTPTransport.new(Mcpizza::Server.build)

# spec/server_spec.rb
require "spec_helper"
require_relative "../lib/mcpizza/server"

RSpec.describe Mcpizza::Server do
  # Save and restore env vars around each example
  around do |example|
    saved = ENV.to_h
    example.run
    ENV.replace(saved)
  end

  def with_env(vars, &block)
    vars.each { |k, v| v ? ENV[k] = v : ENV.delete(k) }
    block.call
  end

  describe ".build" do
    context "with all required env vars set" do
      before do
        ENV["MCPIZZA_BASE_URL"]   = "https://api.example.com"
        ENV["MCPIZZA_AUTH_TOKEN"] = "test_token"
      end

      it "returns an MCP::Server" do
        expect(described_class.build).to be_a(MCP::Server)
      end

      it "registers execute_rest_command as the only tool" do
        server = described_class.build
        expect(server.tools.keys).to eq(["execute_rest_command"])
      end

      it "includes the base URL in the tool description" do
        server = described_class.build
        tool   = server.tools.values.first
        expect(tool.description_value).to include("https://api.example.com")
      end
    end

    context "when MCPIZZA_BASE_URL is missing" do
      before do
        ENV["MCPIZZA_AUTH_TOKEN"] = "test_token"
        ENV.delete("MCPIZZA_BASE_URL")
      end

      it "raises KeyError" do
        expect { described_class.build }.to raise_error(KeyError)
      end
    end

    context "when MCPIZZA_AUTH_TOKEN is missing" do
      before do
        ENV["MCPIZZA_BASE_URL"] = "https://api.example.com"
        ENV.delete("MCPIZZA_AUTH_TOKEN")
      end

      it "raises KeyError" do
        expect { described_class.build }.to raise_error(KeyError)
      end
    end

    context "with custom timeout and memory limit" do
      before do
        ENV["MCPIZZA_BASE_URL"]    = "https://api.example.com"
        ENV["MCPIZZA_AUTH_TOKEN"]  = "test_token"
        ENV["MCPIZZA_TIMEOUT"]     = "30"
        ENV["MCPIZZA_MEMORY_LIMIT"] = "10000000"
      end

      it "builds without error" do
        expect { described_class.build }.not_to raise_error
      end
    end
  end
end

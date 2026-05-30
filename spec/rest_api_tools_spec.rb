# spec/rest_api_tools_spec.rb
require "spec_helper"
require_relative "../lib/mcpizza/rest_api_tools"

RSpec.describe Mcpizza::RestApiTools do
  subject(:tools) do
    described_class.new(base_url: "https://api.example.com", auth_token: "secret_token")
  end

  describe "#fetch" do
    context "GET request" do
      before do
        stub_request(:get, "https://api.example.com/tasks")
          .with(headers: { "Authorization" => "Bearer secret_token" })
          .to_return(
            status: 200,
            body: '[{"id":1,"title":"Buy milk"}]',
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns status, parsed body, and headers" do
        result = tools.fetch("/tasks")
        expect(result["status"]).to eq(200)
        expect(result["body"]).to eq([{ "id" => 1, "title" => "Buy milk" }])
        expect(result["headers"]).to include("content-type" => "application/json")
      end
    end

    context "GET with query params" do
      before do
        stub_request(:get, "https://api.example.com/tasks?page=2&per_page=10")
          .to_return(status: 200, body: "[]", headers: { "Content-Type" => "application/json" })
      end

      it "appends params to the URL" do
        result = tools.fetch("/tasks", page: 2, per_page: 10)
        expect(result["status"]).to eq(200)
      end
    end

    context "POST request with Hash body" do
      before do
        stub_request(:post, "https://api.example.com/tasks")
          .with(
            body: '{"title":"New task"}',
            headers: {
              "Authorization" => "Bearer secret_token",
              "Content-Type"  => "application/json"
            }
          )
          .to_return(status: 201, body: '{"id":2,"title":"New task"}', headers: { "Content-Type" => "application/json" })
      end

      it "JSON-encodes the body and returns the created resource" do
        result = tools.fetch("/tasks", method: "POST", body: { title: "New task" })
        expect(result["status"]).to eq(201)
        expect(result["body"]).to eq({ "id" => 2, "title" => "New task" })
      end
    end

    context "DELETE request" do
      before do
        stub_request(:delete, "https://api.example.com/tasks/1")
          .with(headers: { "Authorization" => "Bearer secret_token" })
          .to_return(status: 204, body: "", headers: {})
      end

      it "sends DELETE and returns status 204" do
        result = tools.fetch("/tasks/1", method: "DELETE")
        expect(result["status"]).to eq(204)
      end
    end

    context "non-JSON response" do
      before do
        stub_request(:get, "https://api.example.com/health")
          .to_return(status: 200, body: "OK", headers: { "Content-Type" => "text/plain" })
      end

      it "returns the raw string body" do
        result = tools.fetch("/health")
        expect(result["body"]).to eq("OK")
      end
    end

    context "unsupported HTTP method" do
      it "raises ArgumentError" do
        expect { tools.fetch("/tasks", method: "FRIDGE") }
          .to raise_error(ArgumentError, /Unsupported HTTP method/)
      end
    end

    context "path security" do
      it "raises ArgumentError if path does not start with '/'" do
        expect { tools.fetch("tasks") }
          .to raise_error(ArgumentError, /must start with/)
      end

      it "raises ArgumentError if path would change the target host" do
        # "@attacker.com/exfil" is the SSRF vector: URI treats everything before
        # "@" as userinfo and the part after as the actual host, so Net::HTTP
        # would connect to attacker.com. The leading-slash guard catches this
        # specific form; the host-equality guard is defense-in-depth for any
        # future bypass that somehow passes a leading slash.
        expect { tools.fetch("@attacker.com/exfil") }
          .to raise_error(ArgumentError)
      end
    end
  end

  describe "#return_results" do
    it "stores and returns the data" do
      data = [{ "id" => 1 }]
      returned = tools.return_results(data)
      expect(returned).to eq(data)
    end

    it "marks result_set? as true" do
      expect { tools.return_results("done") }
        .to change(tools, :result_set?).from(false).to(true)
    end

    it "makes data available via captured_result" do
      tools.return_results({ "count" => 42 })
      expect(tools.captured_result).to eq({ "count" => 42 })
    end
  end

  describe "#result_set?" do
    it "is false on a fresh instance" do
      expect(tools.result_set?).to be(false)
    end
  end
end

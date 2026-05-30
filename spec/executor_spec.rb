# spec/executor_spec.rb
require "spec_helper"
require_relative "../lib/mcpizza/executor"

RSpec.describe Mcpizza::Executor do
  subject(:executor) do
    described_class.new(
      base_url:     "https://api.example.com",
      auth_token:   "secret_token",
      timeout:      2,
      memory_limit: 52_428_800,
    )
  end

  describe "#run" do
    context "when return_results is called" do
      before do
        stub_request(:get, "https://api.example.com/tasks")
          .to_return(
            status: 200,
            body: '[{"id":1,"title":"Buy milk"}]',
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns the value passed to return_results" do
        result = executor.run(<<~RUBY)
          tasks = fetch("/tasks")["body"]
          return_results(tasks.map { |t| t["title"] })
        RUBY
        expect(result).to eq(["Buy milk"])
      end
    end

    context "when return_results is not called" do
      it "returns the last evaluated expression" do
        result = executor.run("6 * 7")
        expect(result).to eq(42)
      end
    end

    context "when agent code raises a Ruby exception" do
      it "raises ExecutionError with class and message" do
        expect { executor.run('raise "something went wrong"') }
          .to raise_error(Mcpizza::ExecutionError, /something went wrong/i)
      end
    end

    context "when execution times out" do
      subject(:slow_executor) do
        described_class.new(
          base_url:     "https://api.example.com",
          auth_token:   "secret_token",
          timeout:      1,
          memory_limit: 52_428_800,
        )
      end

      it "raises ExecutionError mentioning timeout" do
        expect { slow_executor.run("loop {}") }
          .to raise_error(Mcpizza::ExecutionError, /timed out/i)
      end
    end
  end
end

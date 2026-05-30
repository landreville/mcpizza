# lib/mcpizza/rest_api_tools.rb
require "net/http"
require "json"
require "uri"

module Mcpizza
  class RestApiTools
    HTTP_METHODS = {
      "GET"    => Net::HTTP::Get,
      "POST"   => Net::HTTP::Post,
      "PUT"    => Net::HTTP::Put,
      "PATCH"  => Net::HTTP::Patch,
      "DELETE" => Net::HTTP::Delete,
    }.freeze

    def initialize(base_url:, auth_token:)
      @base_url   = base_url
      @auth_token = auth_token
      @result     = nil
      @result_set = false
    end

    # Called from MRuby. opts arrives as a Hash with symbol keys because MRuby
    # keyword-style syntax (method: "GET") becomes {:method=>"GET"} on this side.
    #
    # When opts contains none of the reserved keys (:method, :params, :body),
    # the entire opts hash is treated as query params (e.g. fetch("/tasks", page: 2)).
    RESERVED_KEYS = %i[method params body].freeze
    HTTP_READ_TIMEOUT = 30 # seconds

    def fetch(path, opts = {})
      raise ArgumentError, "path must start with '/'" unless path.start_with?("/")

      method = (opts[:method] || opts["method"] || "GET").to_s.upcase
      body   = opts[:body]   || opts["body"]

      params = opts[:params] || opts["params"] ||
               opts.reject { |k, _| RESERVED_KEYS.include?(k.is_a?(Symbol) ? k : k.to_sym) }

      req_class = HTTP_METHODS[method] or
        raise ArgumentError, "Unsupported HTTP method: #{method}"

      uri      = URI.parse(@base_url + path)
      base_uri = URI.parse(@base_url)
      unless uri.host == base_uri.host && uri.port == base_uri.port
        raise ArgumentError, "path must not change the target host"
      end

      uri.query = URI.encode_www_form(params) unless params.empty?

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.read_timeout = HTTP_READ_TIMEOUT
      http.open_timeout = HTTP_READ_TIMEOUT

      request = req_class.new(uri)
      request["Authorization"] = "Bearer #{@auth_token}"
      request["Accept"]        = "application/json"

      if body
        request["Content-Type"] = "application/json"
        request.body = body.is_a?(String) ? body : JSON.generate(body)
      end

      response = http.request(request)

      raw_body = response.body.to_s
      parsed_body = begin
        JSON.parse(raw_body)
      rescue JSON::ParserError
        raw_body
      end

      {
        "status"  => response.code.to_i,
        "body"    => parsed_body,
        "headers" => response.each_header.to_h,
      }
    end

    def return_results(data)
      @result     = data
      @result_set = true
      data
    end

    def result_set?
      @result_set
    end

    def captured_result
      @result
    end
  end
end

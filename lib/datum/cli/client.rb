require "uri"
require "json"
require "cgi"
require_relative "../version"

# Pure-Ruby HTTP client for bin/datum remote commands. Never follows redirects
# with the Authorization header across origins.
module Datum
  module Cli
    class Client
      class Error < StandardError
        attr_reader :status

        def initialize(message, status: nil)
          @status = status
          super(message)
        end
      end

      Response = Struct.new(:status, :headers, :body, keyword_init: true) do
        def json
          JSON.parse(body)
        rescue JSON::ParserError
          nil
        end
      end

      def initialize(base_url:, token:)
        @base_url = base_url.to_s.sub(%r{/+\z}, "")
        @token = token.to_s
      end

      def request(method, path, query: nil, body: nil, headers: {})
        require "net/http"
        full = path.start_with?("/") ? "#{@base_url}#{path}" : "#{@base_url}/#{path}"
        if query && !query.empty?
          qs = query.compact.map { |k, v| "#{CGI.escape(k.to_s)}=#{CGI.escape(v.to_s)}" }.join("&")
          full = "#{full}#{full.include?("?") ? "&" : "?"}#{qs}" unless qs.empty?
        end
        uri = URI.parse(full)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = 10
        http.read_timeout = 30

        req_class = case method.to_s.upcase
        when "GET" then Net::HTTP::Get
        when "POST" then Net::HTTP::Post
        when "PATCH" then Net::HTTP::Patch
        when "PUT" then Net::HTTP::Put
        when "DELETE" then Net::HTTP::Delete
        else raise Error, "Unsupported HTTP method: #{method}"
        end

        req = req_class.new(uri.request_uri)
        req["Authorization"] = "Bearer #{@token}"
        req["User-Agent"] = "datum-cli/#{Datum::VERSION}"
        req["Accept"] = headers["Accept"] || "application/json"
        headers.each { |k, v| req[k] = v }
        if !body.nil?
          req["Content-Type"] ||= "application/json"
          req.body = body.is_a?(String) ? body : JSON.generate(body)
        end

        res = http.request(req)
        Response.new(status: res.code.to_i, headers: res.to_hash, body: res.body.to_s)
      rescue SystemCallError, SocketError, IOError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => err
        raise Error, "Could not reach #{@base_url}: #{err.message}"
      end

      def call!(method, path, query: nil, body: nil, headers: {})
        res = request(method, path, query: query, body: body, headers: headers)
        return res if res.status.between?(200, 299)

        parsed = res.json
        message = parsed.is_a?(Hash) && parsed.dig("error", "message") ? parsed.dig("error", "message") : "HTTP #{res.status}: #{res.body.strip[0, 200]}"
        raise Error.new(message, status: res.status)
      end
    end
  end
end

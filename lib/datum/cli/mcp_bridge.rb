require "json"
require_relative "client"

# Stdio JSON-RPC 2.0 bridge for `bin/datum mcp`:
# - Remote mode (default): forwards each JSON-RPC line from stdin to POST <url>/mcp
#   using pure Ruby stdlib (zero Rails boot).
# - Local mode (`--local --agent <name_or_id>`): boots Rails once and dispatches
#   directly to Mcp::Server.new(agent).
module Datum
  module Cli
    class McpBridge
      def initialize(input: $stdin, output: $stdout)
        @input = input
        @output = output
        @output.sync = true if @output.respond_to?(:sync=)
      end

      def run_remote(client)
        @input.each_line do |line|
          stripped = line.strip
          next if stripped.empty?

          id = nil
          begin
            parsed = JSON.parse(stripped)
            id = parsed["id"] if parsed.is_a?(Hash)
          rescue JSON::ParserError
            write_json(rpc_error(nil, -32_700, "The line is not valid JSON."))
            next
          end

          begin
            res = client.request("POST", "/mcp", body: stripped, headers: { "Content-Type" => "application/json", "Accept" => "application/json" })
            next if res.status == 202 || res.body.strip.empty?

            if res.status.between?(200, 299)
              @output.puts(res.body.strip)
            else
              parsed_err = res.json
              if parsed_err.is_a?(Hash) && parsed_err["jsonrpc"] == "2.0"
                @output.puts(res.body.strip)
              else
                msg = parsed_err.is_a?(Hash) ? (parsed_err.dig("error", "message") || "HTTP #{res.status}") : "HTTP #{res.status}"
                write_json(rpc_error(id, -32_000, msg)) unless id.nil?
              end
            end
          rescue Client::Error => err
            write_json(rpc_error(id, -32_000, err.message)) unless id.nil?
          end
        end
        0
      end

      def run_local(agent_ref)
        require_relative "../../../config/environment"
        agent = find_local_agent(agent_ref)
        unless agent
          warn "datum mcp: no active agent matching #{agent_ref.inspect}."
          return 1
        end

        server = Mcp::Server.new(agent)
        @input.each_line do |line|
          stripped = line.strip
          next if stripped.empty?

          begin
            parsed = JSON.parse(stripped)
          rescue JSON::ParserError
            write_json(rpc_error(nil, -32_700, "The line is not valid JSON."))
            next
          end

          answer = server.handle(parsed)
          write_json(answer) if answer
        end
        0
      end

      private
        def find_local_agent(ref)
          return nil if ref.nil? || ref.to_s.strip.empty?

          scope = Member.agents_only.active
          if ref.to_s.match?(/\A\d+\z/)
            scope.find_by(id: ref.to_i)
          else
            scope.find_by("LOWER(name) = ?", ref.to_s.strip.downcase)
          end
        end

        def write_json(obj)
          @output.puts(JSON.generate(obj))
        end

        def rpc_error(id, code, message)
          { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
        end
    end
  end
end

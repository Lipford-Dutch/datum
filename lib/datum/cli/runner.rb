require "json"
require "optparse"
require_relative "profiles"
require_relative "client"

# Remote CLI command dispatcher for bin/datum (pure Ruby stdlib, <50ms startup).
module Datum
  module Cli
    class Runner
      COMMANDS = %w[auth pages tables rows views search events api mcp].freeze

      def initialize(argv, stdout: $stdout, stderr: $stderr, stdin: $stdin, profiles: Profiles.new)
        @argv = argv.dup
        @stdout = stdout
        @stderr = stderr
        @stdin = stdin
        @profiles = profiles
        @global = { url: nil, token: nil, profile: nil, json: false }
      end

      def run
        args = extract_global_flags(@argv)
        command = args.shift
        case command
        when "auth" then run_auth(args)
        when "pages" then run_pages(args)
        when "tables" then run_tables(args)
        when "rows" then run_rows(args)
        when "views" then run_views(args)
        when "search" then run_search(args)
        when "events" then run_events(args)
        when "api" then run_api(args)
        when "mcp" then run_mcp(args)
        else
          @stderr.puts "datum: unknown command #{command.inspect}"
          2
        end
      rescue Profiles::Error, Client::Error, OptionParser::ParseError, ArgumentError => err
        @stderr.puts "datum: #{err.message}"
        1
      end

      private
        def extract_global_flags(argv)
          rest = []
          i = 0
          while i < argv.length
            arg = argv[i]
            case arg
            when "--url"
              @global[:url] = argv[i + 1]
              i += 2
            when /\A--url=(.*)\z/
              @global[:url] = Regexp.last_match(1)
              i += 1
            when "--token"
              @global[:token] = argv[i + 1]
              i += 2
            when /\A--token=(.*)\z/
              @global[:token] = Regexp.last_match(1)
              i += 1
            when "--profile"
              @global[:profile] = argv[i + 1]
              i += 2
            when /\A--profile=(.*)\z/
              @global[:profile] = Regexp.last_match(1)
              i += 1
            when "--json"
              @global[:json] = true
              i += 1
            else
              rest << arg
              i += 1
            end
          end
          rest
        end

        def client
          require_relative "client"
          url, token = @profiles.resolve(url: @global[:url], token: @global[:token], profile: @global[:profile])
          Client.new(base_url: url, token: token)
        end

        # The token from standard input, so it is never in the shell's history
        # or the process list: asked for, unechoed, at a terminal; else its first line.
        def read_token
          if @stdin.respond_to?(:tty?) && @stdin.tty?
            require "io/console"
            @stderr.print "Paste the token, then press Enter: "
            line = @stdin.noecho(&:gets)
            @stderr.puts
          else
            line = @stdin.gets
          end
          line.to_s.strip
        end

        def print_json(data)
          @stdout.puts(JSON.pretty_generate(data))
        end

        def run_auth(args)
          sub = args.shift
          case sub
          when "login", "set"
            name = @global[:profile] || "default"
            url = @global[:url]
            token = @global[:token]
            verify = false
            OptionParser.new do |o|
              o.on("--name NAME") { name = it }
              o.on("--verify") { verify = true }
            end.parse!(args)
            raise ArgumentError, "Pass --url (and the token on standard input) to save a profile." if url.nil? || url.empty?

            token = read_token if token.nil? || token == "-"
            raise ArgumentError, "Paste the token when asked, or send it on standard input: datum auth login --url URL < token-file" if token.nil? || token.empty?

            if verify
              require_relative "client"
              Client.new(base_url: url, token: token).call!("GET", "/api/v1/pages", query: { limit: 1 })
            end
            entry = @profiles.set(name: name, url: url, token: token)
            @stdout.puts "Saved profile #{name} (#{entry["url"]})."
            0
          when "list"
            data = @profiles.load
            if @global[:json]
              safe = data["profiles"].transform_values { { "url" => it["url"], "origin" => it["origin"] } }
              print_json({ "default" => data["default"], "profiles" => safe })
            elsif data["profiles"].empty?
              @stdout.puts "No profiles saved."
            else
              data["profiles"].each do |name, info|
                mark = name == data["default"] ? "*" : " "
                @stdout.puts "#{mark} #{name}\t#{info["url"]}"
              end
            end
            0
          when "use"
            name = args.shift or raise ArgumentError, "Usage: datum auth use <profile>"
            @profiles.use(name)
            @stdout.puts "Default profile set to #{name}."
            0
          when "remove", "rm"
            name = args.shift or raise ArgumentError, "Usage: datum auth remove <profile>"
            @profiles.remove(name)
            @stdout.puts "Removed profile #{name}."
            0
          when "status", "whoami"
            res = client.call!("GET", "/api/v1/pages", query: { limit: 1 })
            print_json({ "ok" => true, "pages_total" => res.json["total"] })
            0
          else
            @stderr.puts "Usage: datum auth <login|list|use|remove|status>"
            2
          end
        end

        def run_pages(args)
          sub = args.shift
          case sub
          when "list"
            query = {}
            OptionParser.new do |o|
              o.on("--parent ID") { query["parent_id"] = it }
              o.on("--limit N", Integer) { query["limit"] = it }
              o.on("--offset N", Integer) { query["offset"] = it }
            end.parse!(args)
            print_json(client.call!("GET", "/api/v1/pages", query: query).json)
            0
          when "read", "get"
            id = args.shift or raise ArgumentError, "Usage: datum pages read <id>"
            print_json(client.call!("GET", "/api/v1/pages/#{id}").json)
            0
          when "create"
            payload = {}
            OptionParser.new do |o|
              o.on("--title TEXT") { payload["title"] = it }
              o.on("--kind KIND") { payload["kind"] = it }
              o.on("--parent ID", Integer) { payload["parent_id"] = it }
            end.parse!(args)
            print_json(client.call!("POST", "/api/v1/pages", body: payload).json)
            0
          when "update"
            id = args.shift or raise ArgumentError, "Usage: datum pages update <id> [--title T]"
            payload = {}
            OptionParser.new do |o|
              o.on("--title TEXT") { payload["title"] = it }
              o.on("--parent ID") { payload["parent_id"] = it == "top" ? nil : it.to_i }
            end.parse!(args)
            print_json(client.call!("PATCH", "/api/v1/pages/#{id}", body: payload).json)
            0
          when "body"
            id = args.shift or raise ArgumentError, "Usage: datum pages body <id> [--markdown TEXT | --html TEXT | --file PATH] [--version N]"
            payload = {}
            OptionParser.new do |o|
              o.on("--markdown TEXT") { payload["markdown"] = it }
              o.on("--html TEXT") { payload["html"] = it }
              o.on("--file PATH") { payload["markdown"] = File.read(it) }
              o.on("--version N", Integer) { payload["body_version"] = it }
            end.parse!(args)
            print_json(client.call!("PUT", "/api/v1/pages/#{id}/body", body: payload).json)
            0
          when "trash", "delete"
            id = args.shift or raise ArgumentError, "Usage: datum pages trash <id>"
            print_json(client.call!("DELETE", "/api/v1/pages/#{id}").json)
            0
          else
            @stderr.puts "Usage: datum pages <list|read|create|update|body|trash>"
            2
          end
        end

        def run_tables(args)
          sub = args.shift
          case sub
          when "read", "get"
            id = args.shift or raise ArgumentError, "Usage: datum tables read <id>"
            print_json(client.call!("GET", "/api/v1/tables/#{id}").json)
            0
          else
            @stderr.puts "Usage: datum tables read <id>"
            2
          end
        end

        def run_rows(args)
          sub = args.shift
          case sub
          when "list"
            table_id = args.shift or raise ArgumentError, "Usage: datum rows list <table_id>"
            query = {}
            OptionParser.new do |o|
              o.on("--view ID") { query["view"] = it }
              o.on("--filter JSON") { query["filter"] = it }
              o.on("--sort SPEC") { query["sort"] = it }
              o.on("--limit N", Integer) { query["limit"] = it }
              o.on("--offset N", Integer) { query["offset"] = it }
            end.parse!(args)
            print_json(client.call!("GET", "/api/v1/tables/#{table_id}/rows", query: query).json)
            0
          when "read", "get"
            id = args.shift or raise ArgumentError, "Usage: datum rows read <id>"
            print_json(client.call!("GET", "/api/v1/rows/#{id}").json)
            0
          when "create"
            table_id = args.shift or raise ArgumentError, "Usage: datum rows create <table_id> --values JSON"
            values = nil
            OptionParser.new do |o|
              o.on("--values JSON") { values = parse_json_arg(it, "--values") }
            end.parse!(args)
            raise ArgumentError, "--values JSON is required." unless values.is_a?(Hash)

            print_json(client.call!("POST", "/api/v1/tables/#{table_id}/rows", body: { "values" => values }).json)
            0
          when "update"
            id = args.shift or raise ArgumentError, "Usage: datum rows update <id> --values JSON [--version V]"
            values = nil
            version = nil
            OptionParser.new do |o|
              o.on("--values JSON") { values = parse_json_arg(it, "--values") }
              o.on("--version V") { version = it }
            end.parse!(args)
            raise ArgumentError, "--values JSON is required." unless values.is_a?(Hash)

            headers = version ? { "If-Match" => version } : {}
            print_json(client.call!("PATCH", "/api/v1/rows/#{id}", body: { "values" => values }, headers: headers).json)
            0
          when "trash", "delete"
            id = args.shift or raise ArgumentError, "Usage: datum rows trash <id>"
            print_json(client.call!("DELETE", "/api/v1/rows/#{id}").json)
            0
          else
            @stderr.puts "Usage: datum rows <list|read|create|update|trash>"
            2
          end
        end

        def run_views(args)
          sub = args.shift
          case sub
          when "read", "get"
            id = args.shift or raise ArgumentError, "Usage: datum views read <id>"
            print_json(client.call!("GET", "/api/v1/views/#{id}").json)
            0
          when "export"
            id = args.shift or raise ArgumentError, "Usage: datum views export <id>"
            res = client.call!("GET", "/api/v1/views/#{id}/export", headers: { "Accept" => "text/csv" })
            @stdout.write(res.body)
            0
          when "board"
            id = args.shift or raise ArgumentError, "Usage: datum views board <id>"
            print_json(client.call!("GET", "/api/v1/views/#{id}/board").json)
            0
          when "calendar"
            id = args.shift or raise ArgumentError, "Usage: datum views calendar <id> --from YYYY-MM-DD --to YYYY-MM-DD"
            query = {}
            OptionParser.new do |o|
              o.on("--from DATE") { query["from"] = it }
              o.on("--to DATE") { query["to"] = it }
              o.on("--limit N", Integer) { query["limit"] = it }
              o.on("--offset N", Integer) { query["offset"] = it }
            end.parse!(args)
            print_json(client.call!("GET", "/api/v1/views/#{id}/calendar", query: query).json)
            0
          else
            @stderr.puts "Usage: datum views <read|export|board|calendar>"
            2
          end
        end

        def run_search(args)
          query = {}
          OptionParser.new do |o|
            o.on("--group GROUP") { query["group"] = it }
            o.on("--limit N", Integer) { query["limit"] = it }
            o.on("--offset N", Integer) { query["offset"] = it }
          end.parse!(args)
          q = args.join(" ").strip
          raise ArgumentError, "Usage: datum search <query>" if q.empty?

          query["q"] = q
          print_json(client.call!("GET", "/api/v1/search", query: query).json)
          0
        end

        def run_events(args)
          args.shift if args.first == "list"
          query = {}
          OptionParser.new do |o|
            o.on("--after ID", Integer) { query["after"] = it }
            o.on("--kind KINDS") { query["kind"] = it }
            o.on("--table ID", Integer) { query["table_id"] = it }
            o.on("--limit N", Integer) { query["limit"] = it }
            o.on("--generation TEXT") { query["generation"] = it }
          end.parse!(args)
          print_json(client.call!("GET", "/api/v1/events", query: query).json)
          0
        end

        def run_api(args)
          method = args.shift
          path = args.shift
          raise ArgumentError, "Usage: datum api <METHOD> <PATH> [--data JSON] [--query K=V]" if method.nil? || path.nil?

          body = nil
          query = {}
          OptionParser.new do |o|
            o.on("-d JSON", "--data JSON") { body = it }
            o.on("-q PAIR", "--query PAIR") do |pair|
              k, v = pair.split("=", 2)
              query[k] = v.to_s
            end
          end.parse!(args)
          res = client.call!(method, path, query: query, body: body)
          if (parsed = res.json)
            print_json(parsed)
          else
            @stdout.write(res.body)
          end
          0
        end

        def run_mcp(args)
          require_relative "mcp_bridge"
          local = false
          agent = nil
          OptionParser.new do |o|
            o.on("--local") { local = true }
            o.on("--agent NAME_OR_ID") { agent = it }
          end.parse!(args)
          bridge = McpBridge.new(input: @stdin, output: @stdout)
          if local
            raise ArgumentError, "--agent <name_or_id> is required with --local." if agent.nil? || agent.empty?

            bridge.run_local(agent)
          else
            bridge.run_remote(client)
          end
        end

        def parse_json_arg(raw, flag)
          JSON.parse(raw)
        rescue JSON::ParserError
          raise ArgumentError, "#{flag} must be valid JSON."
        end
    end
  end
end

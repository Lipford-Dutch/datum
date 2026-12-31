require "test_helper"
require "socket"
require "stringio"
require "tmpdir"
require "open3"
require_relative "../../../lib/datum/cli/runner"

# Remote bin/datum CLI & MCP stdio bridge tests (v0.2.0): profile storage
# (0600), strict token-origin pinning, remote HTTP commands, remote MCP bridge,
# and local in-process MCP stdio.
class DatumCliTest < ActiveSupport::TestCase
  setup do
    @tmpdir = Dir.mktmpdir("datum-cli-test")
    @profiles_path = File.join(@tmpdir, "profiles.json")
    @profiles = Datum::Cli::Profiles.new(path: @profiles_path)
  end

  teardown do
    FileUtils.rm_rf(@tmpdir)
  end

  test "profiles save with 0600 permissions and enforce strict token-origin pinning" do
    @profiles.set(name: "prod", url: "https://datum.example.com/", token: "datum_secret_123")
    assert_equal 0o600, File.stat(@profiles_path).mode & 0o777

    url, token = @profiles.resolve(profile: "prod")
    assert_equal "https://datum.example.com", url
    assert_equal "datum_secret_123", token

    # Different origin with profile token MUST be refused.
    err = assert_raises(Datum::Cli::Profiles::Error) do
      @profiles.resolve(url: "https://evil.example.org", profile: "prod")
    end
    assert_match(/Refusing to send token/, err.message)

    # Explicit --token overrides and succeeds.
    url2, token2 = @profiles.resolve(url: "https://other.example.org", token: "datum_other", profile: "prod")
    assert_equal [ "https://other.example.org", "datum_other" ], [ url2, token2 ]
  end

  test "auth commands manage profiles without printing tokens" do
    out, err, code = run_cli(%w[auth login --url https://datum.example.com --token datum_super_secret --profile main])
    assert_equal 0, code, err
    assert_includes out, "Saved profile main"
    assert_no_match "datum_super_secret", out

    out, _, code = run_cli(%w[auth list])
    assert_equal 0, code
    assert_includes out, "main"
    assert_no_match "datum_super_secret", out

    out, _, code = run_cli(%w[auth remove main])
    assert_equal 0, code
    assert_includes out, "Removed profile main"
  end

  test "auth login reads the token from standard input when --token is left out or is -, so it stays out of shell history" do
    [ %w[auth login --url https://datum.example.com --profile piped], %w[auth login --url https://datum.example.com --token - --profile dashed] ].each do |argv|
      out, err, code = run_cli(argv, stdin: StringIO.new("datum_from_stdin\n"))
      assert_equal 0, code, err
      assert_no_match "datum_from_stdin", out
      assert_equal "datum_from_stdin", @profiles.load.dig("profiles", argv.last, "token")
    end

    _, err, code = run_cli(%w[auth login --url https://datum.example.com], stdin: StringIO.new(""))
    assert_equal 1, code
    assert_includes err, "Paste the token"
  end

  test "remote commands and MCP HTTP bridge talk to a server over HTTP without booting Rails" do
    with_mock_server do |base_url, requests|
      out, err, code = run_cli([ "pages", "list", "--url", base_url, "--token", "datum_tok" ])
      assert_equal 0, code, err
      assert_equal 1, JSON.parse(out)["total"]
      assert_equal "Bearer datum_tok", requests.last[:auth]
      assert_equal "/api/v1/pages", requests.last[:path]

      out, err, code = run_cli([ "events", "--after", "5", "--url", base_url, "--token", "datum_tok" ])
      assert_equal 0, code, err
      assert_equal 5, JSON.parse(out)["after"]
      assert_equal "/api/v1/events?after=5", requests.last[:path]

      # Remote MCP stdio bridge
      stdin = StringIO.new(
        JSON.generate({ jsonrpc: "2.0", id: 1, method: "ping" }) + "\n" +
        JSON.generate({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n"
      )
      out, err, code = run_cli([ "mcp", "--url", base_url, "--token", "datum_tok" ], stdin: stdin)
      assert_equal 0, code, err
      lines = out.lines.map { JSON.parse(it) }
      assert_equal 1, lines.size, "notification produces no stdout line"
      assert_equal 1, lines.first["id"]
      assert_equal({}, lines.first["result"])
    end
  end

  test "bin/datum remote subprocess runs cleanly without booting Rails" do
    out, err, status = Open3.capture3({ "DATUM_PROFILES_PATH" => @profiles_path }, Rails.root.join("bin/datum").to_s, "auth", "list")
    assert_equal 0, status.exitstatus, err
    assert_includes out, "No profiles saved."
  end

  test "bin/datum finds the command after global flags, with their values or without" do
    [ %w[--profile prod auth list], %w[--url http://x --token t --json auth list], %w[--profile=prod --json auth list] ].each do |argv|
      out, err, status = Open3.capture3({ "DATUM_PROFILES_PATH" => @profiles_path }, Rails.root.join("bin/datum").to_s, *argv)
      assert_equal 0, status.exitstatus, "#{argv.join(" ")}: #{err}"
      assert_match(/No profiles saved|"profiles"/, out)
    end
  end

  private
    def run_cli(argv, stdin: StringIO.new)
      out = StringIO.new
      err = StringIO.new
      code = Datum::Cli::Runner.new(argv, stdout: out, stderr: err, stdin: stdin, profiles: @profiles).run
      [ out.string, err.string, code ]
    end

    def with_mock_server
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      requests = []
      thread = Thread.new do
        loop do
          socket = server.accept
          req_line = socket.gets
          next unless req_line

          method, path = req_line.split(" ", 3)
          headers = {}
          while (line = socket.gets) && line != "\r\n"
            k, v = line.split(":", 2)
            headers[k.downcase] = v.strip
          end
          len = headers["content-length"].to_i
          body = len.positive? ? socket.read(len) : ""
          # "/" is some other program on the computer looking what answers there.
          requests << { method: method, path: path, auth: headers["authorization"], body: body } unless path == "/"

          status, resp_body =
            if path.start_with?("/api/v1/pages")
              [ "200 OK", JSON.generate({ data: [ { id: 1, title: "Home" } ], total: 1 }) ]
            elsif path.start_with?("/api/v1/events")
              [ "200 OK", JSON.generate({ data: [], after: 5, next_after: 5, has_more: false, limit: 100 }) ]
            elsif path == "/mcp"
              msg = JSON.parse(body)
              if msg.key?("id")
                [ "200 OK", JSON.generate({ jsonrpc: "2.0", id: msg["id"], result: {} }) ]
              else
                [ "202 Accepted", "" ]
              end
            else
              [ "404 Not Found", JSON.generate({ error: { message: "Not found" } }) ]
            end
          socket.write("HTTP/1.1 #{status}\r\nContent-Type: application/json\r\nContent-Length: #{resp_body.bytesize}\r\nConnection: close\r\n\r\n#{resp_body}")
          socket.close
        rescue IOError, Errno::EBADF
          break
        end
      end
      yield "http://127.0.0.1:#{port}", requests
    ensure
      server&.close
      thread&.join(1)
    end
end

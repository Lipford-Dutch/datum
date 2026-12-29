require "test_helper"

# Canonical absolute "url" on API, MCP, and webhook page, table, and row
# payloads whenever DATUM_URL is configured (omitted when unset).
class CanonicalUrlTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @agent = Member.add_agent(owner: members(:owner), name: "Link bot", role: "owner")
    @token = Token.issue(@agent, name: "Bot").token
    @auth = { "Authorization" => "Bearer #{@token}" }
    @jobs = create_jobs_table
    @listener = WebhookListener.new
  end

  teardown { @listener&.close }

  test "API, MCP, and webhook payloads omit url when DATUM_URL is unset" do
    with_datum_url(nil) do
      get "/api/v1/pages/#{pages(:handbook).id}", headers: @auth
      assert_response :success
      assert_not response.parsed_body["data"].key?("url")

      get "/api/v1/tables/#{@jobs.table.id}", headers: @auth
      assert_response :success
      assert_not response.parsed_body["data"].key?("url")

      get "/api/v1/rows/#{@jobs.roof.id}", headers: @auth
      assert_response :success
      assert_not response.parsed_body["data"].key?("url")

      mcp_row = mcp_call("read_row", { "id" => @jobs.roof.id })
      assert_not mcp_row["data"].key?("url")

      create_webhook(@listener.url)
      perform_enqueued_jobs do
        Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "1400" })
      end
      body = JSON.parse(@listener.next_request.body)
      assert_not body["table"].key?("url")
      assert_not body["row"].key?("url")
    end
  end

  test "API, MCP, and webhook payloads include canonical absolute url when DATUM_URL is set" do
    with_datum_url("https://datum.example.com/") do
      get "/api/v1/pages", headers: @auth
      assert_response :success
      handbook = response.parsed_body["data"].find { it["id"] == pages(:handbook).id }
      assert_equal "https://datum.example.com/pages/#{pages(:handbook).id}", handbook["url"]

      get "/api/v1/pages/#{pages(:handbook).id}", headers: @auth
      assert_response :success
      assert_equal "https://datum.example.com/pages/#{pages(:handbook).id}", response.parsed_body.dig("data", "url")

      get "/api/v1/tables/#{@jobs.table.id}", headers: @auth
      assert_response :success
      assert_equal "https://datum.example.com/pages/#{@jobs.table.id}", response.parsed_body.dig("data", "url")

      get "/api/v1/rows/#{@jobs.roof.id}", headers: @auth
      assert_response :success
      assert_equal "https://datum.example.com/pages/#{@jobs.roof.id}", response.parsed_body.dig("data", "url")

      get "/api/v1/tables/#{@jobs.table.id}/rows", headers: @auth
      assert_response :success
      roof = response.parsed_body["data"].find { it["id"] == @jobs.roof.id }
      assert_equal "https://datum.example.com/pages/#{@jobs.roof.id}", roof["url"]

      mcp_page = mcp_call("read_page", { "id" => pages(:handbook).id })
      assert_equal "https://datum.example.com/pages/#{pages(:handbook).id}", mcp_page.dig("data", "url")

      mcp_table = mcp_call("read_table", { "id" => @jobs.table.id })
      assert_equal "https://datum.example.com/pages/#{@jobs.table.id}", mcp_table.dig("data", "url")

      mcp_row = mcp_call("read_row", { "id" => @jobs.roof.id })
      assert_equal "https://datum.example.com/pages/#{@jobs.roof.id}", mcp_row.dig("data", "url")

      create_webhook(@listener.url)
      perform_enqueued_jobs do
        Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "1500" })
      end
      body = JSON.parse(@listener.next_request.body)
      assert_equal "https://datum.example.com/pages/#{@jobs.table.id}", body.dig("table", "url")
      assert_equal "https://datum.example.com/pages/#{@jobs.roof.id}", body.dig("row", "url")

      rule_result = Rules::Edit.new(members(:owner), @jobs.table).create(
        "trigger" => "created", "action" => "webhook",
        "url" => @listener.url, "allow_private" => "1"
      )
      assert rule_result.ok?, rule_result.problems.join(", ")
      created = nil
      perform_enqueued_jobs do
        created = Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Porch").row
      end
      # Drain both the generic webhook and the rule webhook deliveries
      payloads = 2.times.map { JSON.parse(@listener.next_request.body) }
      rule_payload = payloads.find { it["event"] == "rule.fired" }
      assert_equal "https://datum.example.com/pages/#{@jobs.table.id}", rule_payload.dig("table", "url")
      assert_equal "https://datum.example.com/pages/#{created.id}", rule_payload.dig("row", "url")
    end
  end

  test "the workspace handbook names this install's address, by REST, MCP resource and MCP prompt" do
    { "https://team.example/" => "https://team.example", nil => "http://www.example.com" }.each do |configured, shown|
      with_datum_url(configured) do
        get "/api/v1/skill.md", headers: @auth
        handbooks = { "skill.md" => response.body,
          "resource" => mcp("resources/read", "uri" => "datum://workspace/skill").dig("contents", 0, "text"),
          "prompt" => mcp("prompts/get", "name" => "explore_workspace").dig("messages", 0, "content", "text") }
        handbooks.each do |from, text|
          assert_includes text, "**Base URL:** `#{shown}`", from
          assert_includes text, "**MCP Endpoint:** `#{shown}/mcp`", from
          assert_no_match "datum.example.com", text, from
        end
      end
    end
  end

  private
    def mcp(method, params)
      post "/mcp", params: JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params }),
        headers: @auth.merge("Content-Type" => "application/json", "Accept" => "application/json")
      assert_response :success
      response.parsed_body["result"]
    end

    def with_datum_url(value)
      previous = ENV["DATUM_URL"]
      value.nil? ? ENV.delete("DATUM_URL") : ENV["DATUM_URL"] = value
      yield
    ensure
      previous.nil? ? ENV.delete("DATUM_URL") : ENV["DATUM_URL"] = previous
    end

    def mcp_call(name, arguments)
      post "/mcp", params: JSON.generate({
        "jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
        "params" => { "name" => name, "arguments" => arguments }
      }), headers: @auth.merge("Content-Type" => "application/json", "Accept" => "application/json")
      assert_response :success
      JSON.parse(response.parsed_body.dig("result", "content", 0, "text"))
    end
end

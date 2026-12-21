require "test_helper"

# The MCP server at /mcp (M11): initialize, tools/list and a call of each
# tool, through the same objects as the API; refused without a token.
class McpTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @agent, @token = create_agent(members(:editor))
  end

  test "initialize, then the initialized notification, ping and tools/list" do
    answer = rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" } })
    assert_response :success
    assert_equal "application/json", response.media_type
    assert_equal({ "jsonrpc" => "2.0", "id" => 1 }, answer.slice("jsonrpc", "id"))
    assert_equal "2025-06-18", answer.dig("result", "protocolVersion")
    assert_equal({
      "tools" => { "listChanged" => false },
      "resources" => { "subscribe" => false, "listChanged" => false },
      "prompts" => { "listChanged" => false }
    }, answer.dig("result", "capabilities"))
    assert_equal "datum", answer.dig("result", "serverInfo", "name")
    assert_equal "2025-06-18", rpc("initialize", { protocolVersion: "1999-01-01" }).dig("result", "protocolVersion"), "an unknown version gets the newest"

    api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", method: "notifications/initialized" })
    assert_response :accepted
    assert_empty response.body
    assert_equal({}, rpc("ping")["result"])

    tools = rpc("tools/list").dig("result", "tools")
    assert_operator tools.size, :>=, 27
    %w[list_pages read_page create_page update_page update_page_body trash_page read_table duplicate_table add_field update_field delete_field preview_formula list_rows read_row create_row update_row trash_row batch_rows create_view update_view delete_view read_board read_calendar list_comments add_comment list_events list_members list_attachments search list_rules create_rule update_rule toggle_rule delete_rule].each do |name|
      assert_includes tools.map { it["name"] }, name
    end
    tools.each do |tool|
      assert_match(/\A[A-Z].+\.\z/, tool["description"], tool["name"])
      assert_equal "object", tool.dig("inputSchema", "type")
      assert_equal false, tool.dig("inputSchema", "additionalProperties")
      assert (tool.dig("inputSchema", "required") - tool.dig("inputSchema", "properties").keys).empty?, tool["name"]
      annotations = tool["annotations"]
      assert_kind_of Hash, annotations, tool["name"]
      assert_equal false, annotations["openWorldHint"], tool["name"]
      %w[readOnlyHint destructiveHint idempotentHint].each { |hint| assert_includes [ true, false ], annotations[hint], "#{tool["name"]} #{hint}" }
    end
  end

  test "duplicate_table makes the copy beside the table, as the API does" do
    copied = call("duplicate_table", "table_id" => @jobs.table.id, "name" => "Jobs again", "include_rows" => true, "copy_links" => false)
    assert_not copied["isError"], copied.dig("content", 0, "text")
    data = copied["structuredContent"]
    assert_equal [ "Jobs again", "duplicate", 2 ], [ data.dig("data", "title"), data.dig("task", "kind"), data.dig("task", "rows") ]
    assert_equal [ @jobs.table.parent_id ].compact, [ Page.find(data.dig("data", "id")).parent_id ].compact

    _, viewer_token = create_agent(members(:owner), role: "viewer", name: "Reader")
    @token = viewer_token
    assert call("duplicate_table", "table_id" => @jobs.table.id)["isError"]
  end

  test "each tool does what the API does" do
    pages = call("list_pages")
    assert_includes pages.dig("structuredContent", "data").map { it["title"] }, "Jobs"
    assert_equal pages.dig("structuredContent"), JSON.parse(pages.dig("content", 0, "text")), "the text is the same JSON"
    assert_equal "Handbook", call("read_page", "id" => pages(:handbook).id).dig("structuredContent", "data", "title")
    assert_equal %w[Name Price Status], call("read_table", "id" => @jobs.table.id).dig("structuredContent", "data", "fields").map { it["name"] }

    created = call("create_row", "table_id" => @jobs.table.id, "values" => { "Name" => "Deck", "Price" => 40, "Status" => "Open" })
    assert_not created["isError"], created.dig("content", 0, "text")
    deck = created.dig("structuredContent", "data", "id")
    listed = call("list_rows", "table_id" => @jobs.table.id, "filter" => [ { "field" => "Status", "op" => "is", "value" => "Open" } ],
      "sort" => [ { "field" => "Price", "direction" => "asc" } ])
    assert_equal [ %w[Deck Roof], 2 ], [ listed.dig("structuredContent", "data").map { it["title"] }, listed.dig("structuredContent", "total") ]

    version = call("read_row", "id" => deck).dig("structuredContent", "data", "version")
    updated = call("update_row", "id" => deck, "values" => { "Price" => 45 }, "version" => version)
    assert_equal 45, updated.dig("structuredContent", "data", "values", @jobs.price.key)
    stale = call("update_row", "id" => deck, "values" => { "Price" => 50 }, "version" => version)
    assert stale["isError"]
    assert_match "Someone else changed this row", stale.dig("content", 0, "text")

    comment = call("add_comment", "page_id" => deck, "text" => "Measured.")
    assert_equal "Measured.", comment.dig("structuredContent", "data", "text")
    assert_equal @agent.id, Comment.last.member_id

    search = call("search", "q" => "deck")
    assert_not search["isError"]
    assert_equal [ [ "row", "Deck" ] ], search.dig("structuredContent", "data").map { it.values_at("kind", "title") }
  end

  test "update_field with the choices by name keeps the rows' values, and says what removes (#92, #98)" do
    rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" } })
    result = call("update_field", "id" => @jobs.status.id, "choices" => %w[Open Done Waiting])
    assert_not result["isError"], result.inspect
    assert_equal @jobs.open, @jobs.roof.reload.values[@jobs.status.key]
    assert_equal 3, @jobs.status.reload.value_type.choices.size

    tool = rpc("tools/list").dig("result", "tools").find { it["name"] == "update_field" }
    assert_equal true, tool.dig("annotations", "destructiveHint")
    assert_match "Leaving one out is refused unless remove_choices is true", tool.dig("inputSchema", "properties", "choices", "description")
    assert_match "add_choices", tool["description"]
  end

  test "a refusal comes back as a tool error with the API's sentence" do
    bad = call("create_row", "table_id" => @jobs.table.id, "values" => { "Price" => "lots" })
    assert bad["isError"]
    assert_equal "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.", bad.dig("content", 0, "text")
    assert_equal 422, bad.dig("structuredContent", "error", "status")
    blank = call("create_row", "table_id" => @jobs.table.id, "values" => nil)
    assert blank["isError"], "values: null is refused, not a blank row"
    assert_equal "values is needed.", blank.dig("content", 0, "text")
    assert_equal 2, @jobs.table.live_rows.count
    [ 5, "abc", "", { "v" => 1 }, [ "1" ] ].each do |version|
      wrong = call("update_row", "id" => @jobs.roof.id, "values" => { "Price" => 1 }, "version" => version)
      assert_equal 422, wrong.dig("structuredContent", "error", "status"), version.inspect
    end
    assert_match "is not an argument of read_row", call("read_row", "id" => 1, "colour" => "red").dig("content", 0, "text")
    assert_match "id is needed", call("read_row").dig("content", 0, "text")
    assert_equal(-32_601, rpc("unknown/method").dig("error", "code"))
    assert_equal(-32_602, rpc("tools/call", { name: "drop_tables" }).dig("error", "code"))
  end

  test "an agent of a member made a viewer is refused at once (#54)" do
    assert_equal({}, rpc("ping")["result"])
    members(:editor).change_role("viewer")
    api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_pages" } })
    assert_response :unauthorized
  end

  test "without a token, a call is refused; GET and DELETE are not offered; another site's page is refused" do
    body = api(:post, "/mcp", token: nil, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_pages" } })
    assert_response :unauthorized
    assert_match "Send an API token", body.dig("error", "message")
    api(:post, "/mcp", token: "datum_wrong", params: { jsonrpc: "2.0", id: 1, method: "initialize" })
    assert_response :unauthorized
    get "/mcp"
    assert_response :method_not_allowed
    delete "/mcp", headers: { "Authorization" => "Bearer #{@token}" }
    assert_response :method_not_allowed
    api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "ping" }, headers: { "Origin" => "https://evil.example" })
    assert_response :forbidden
  end

  private
    def rpc(method, params = nil)
      api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: method, params: params }.compact)
    end

    def call(name, arguments = {}) = rpc("tools/call", { name: name, arguments: arguments })["result"]
end

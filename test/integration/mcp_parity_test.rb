require "test_helper"

# MCP v0.2.0 parity: expanded tools, annotations, Resources, and Prompts.
class McpParityTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table(title: "Jobs")
    @due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @due.key => "2026-11-15" })
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @board = edit.create("layout" => "board").view
    @calendar = edit.create("layout" => "calendar").view
    @agent, @token = create_agent(members(:editor), name: "MCP bot")
  end

  test "expanded MCP tools cover pages, body, fields, preview_formula, batch, views, comments, events, members, rules, attachments" do
    # Page CRUD + body + trash
    page_res = call("create_page", "title" => "Notes", "kind" => "page")
    assert_not page_res["isError"]
    page_id = page_res.dig("structuredContent", "data", "id")

    renamed = call("update_page", "id" => page_id, "title" => "Field notes")
    assert_equal "Field notes", renamed.dig("structuredContent", "data", "title")

    body_res = call("update_page_body", "id" => page_id, "markdown" => "## Summary\n\nAll set.", "body_version" => 0)
    assert_not body_res["isError"]
    assert_equal 1, body_res.dig("structuredContent", "data", "body_version")
    assert_includes body_res.dig("structuredContent", "data", "body", "html"), "<h2>Summary</h2>"

    stale = call("update_page_body", "id" => page_id, "markdown" => "Stale", "body_version" => 0)
    assert stale["isError"]
    assert_equal "conflict", stale.dig("structuredContent", "error", "code")
    assert_equal true, stale.dig("structuredContent", "error", "retryable")

    attachments = call("list_attachments", "page_id" => page_id)
    assert_not attachments["isError"]
    assert_equal [], attachments.dig("structuredContent", "data")

    trashed = call("trash_page", "id" => page_id)
    assert_equal true, trashed.dig("structuredContent", "data", "trashed")

    # Fields CRUD + preview_formula
    field_res = call("add_field", "table_id" => @jobs.table.id, "name" => "Qty", "type" => "number")
    assert_not field_res["isError"]
    field_id = field_res.dig("structuredContent", "data", "id")

    updated_field = call("update_field", "id" => field_id, "name" => "Quantity")
    assert_equal "Quantity", updated_field.dig("structuredContent", "data", "name")

    preview = call("preview_formula", "table_id" => @jobs.table.id, "formula" => "{Price} * 2")
    assert_not preview["isError"]
    assert_equal true, preview.dig("structuredContent", "data", "ok")

    deleted_field = call("delete_field", "id" => field_id)
    assert_equal true, deleted_field.dig("structuredContent", "data", "deleted")

    # Batch rows + trash_row
    batch = call("batch_rows", "table_id" => @jobs.table.id, "add" => [ { "values" => { "Name" => "Gutter", "Price" => 300 } } ])
    assert_not batch["isError"]
    gutter_id = batch.dig("structuredContent", "data", "added", 0, "id")
    assert_equal true, call("trash_row", "id" => gutter_id).dig("structuredContent", "data", "trashed")

    # Views CRUD + read_board + read_calendar
    view_res = call("create_view", "table_id" => @jobs.table.id, "name" => "Open", "layout" => "grid")
    assert_not view_res["isError"]
    view_id = view_res.dig("structuredContent", "data", "id")
    assert_equal "Open jobs", call("update_view", "id" => view_id, "name" => "Open jobs").dig("structuredContent", "data", "name")
    assert_equal true, call("delete_view", "id" => view_id).dig("structuredContent", "data", "deleted")

    board = call("read_board", "view_id" => @board.id)
    assert_not board["isError"]
    assert board.dig("structuredContent", "data", "columns").any?

    cal = call("read_calendar", "view_id" => @calendar.id, "from" => "2026-11-01", "to" => "2026-12-01")
    assert_not cal["isError"]
    assert_equal 1, cal.dig("structuredContent", "total")

    # Comments, events, members
    call("add_comment", "page_id" => @jobs.roof.id, "text" => "Checked")
    comments = call("list_comments", "page_id" => @jobs.roof.id)
    assert_equal 1, comments.dig("structuredContent", "total")

    events = call("list_events", "after" => 0, "limit" => 20)
    assert_not events["isError"]
    assert events.dig("structuredContent", "data").any?

    members_list = call("list_members")
    assert_not members_list["isError"]
    assert members_list.dig("structuredContent", "data").none? { it.key?("email") }

    # Rules CRUD + toggle
    rule = call("create_rule", "table_id" => @jobs.table.id, "trigger" => "created", "action" => "set_field", "set_field" => "Status", "set_value" => "Open")
    assert_not rule["isError"]
    rule_id = rule.dig("structuredContent", "data", "id")
    assert_equal 1, call("list_rules", "table_id" => @jobs.table.id).dig("structuredContent", "total")
    assert_equal false, call("toggle_rule", "id" => rule_id, "enabled" => false).dig("structuredContent", "data", "enabled")
    assert_equal true, call("delete_rule", "id" => rule_id).dig("structuredContent", "data", "deleted")
  end

  test "MCP resources list, templates, read, and Access enforcement" do
    listed = rpc("resources/list").dig("result", "resources")
    assert_includes listed.map { it["uri"] }, "datum://workspace/skill"

    templates = rpc("resources/templates/list").dig("result", "resourceTemplates")
    assert_equal %w[datum://pages/{id} datum://tables/{id}/schema datum://tables/{id}/views/{view_id}/csv], templates.map { it["uriTemplate"] }

    skill = rpc("resources/read", { uri: "datum://workspace/skill" }).dig("result", "contents", 0)
    assert_equal "text/markdown", skill["mimeType"]
    assert_includes skill["text"], "Jobs"

    page_res = rpc("resources/read", { uri: "datum://pages/#{pages(:handbook).id}" }).dig("result", "contents", 0)
    assert_equal "application/json", page_res["mimeType"]
    assert_equal "Handbook", JSON.parse(page_res["text"]).dig("data", "title")

    schema = rpc("resources/read", { uri: "datum://tables/#{@jobs.table.id}/schema" }).dig("result", "contents", 0)
    assert_equal "Jobs", JSON.parse(schema["text"]).dig("data", "title")

    csv = rpc("resources/read", { uri: "datum://tables/#{@jobs.table.id}/views/#{@jobs.table.default_view.id}/csv" }).dig("result", "contents", 0)
    assert_equal "text/csv", csv["mimeType"]
    assert_includes csv["text"], "Roof"

    # Restricted page returns resource not found (-32002)
    secret = Page.add(created_by: members(:owner), title: "Secret")
    Sharing.new(members(:owner), secret).restrict
    denied = rpc("resources/read", { uri: "datum://pages/#{secret.id}" })
    assert_equal(-32_002, denied.dig("error", "code"))
  end

  test "MCP prompts list and get" do
    prompts = rpc("prompts/list").dig("result", "prompts")
    assert_equal %w[explore_workspace query_table build_formula], prompts.map { it["name"] }

    explore = rpc("prompts/get", { name: "explore_workspace" }).dig("result", "messages", 0, "content", "text")
    assert_includes explore, "Jobs"

    query = rpc("prompts/get", { name: "query_table", arguments: { table_id: @jobs.table.id.to_s, goal: "Find expensive jobs" } }).dig("result", "messages", 0, "content", "text")
    assert_includes query, "Find expensive jobs"
    assert_includes query, "Price"

    formula = rpc("prompts/get", { name: "build_formula", arguments: { table_id: @jobs.table.id.to_s, description: "Tax" } }).dig("result", "messages", 0, "content", "text")
    assert_includes formula, "preview_formula"
    assert_includes formula, "Tax"
  end

  private
    def rpc(method, params = nil)
      body = { jsonrpc: "2.0", id: 1, method: method }
      body[:params] = params if params
      api(:post, "/mcp", token: @token, params: body)
    end

    def call(name, arguments = {})
      rpc("tools/call", { name: name, arguments: arguments })["result"]
    end
end

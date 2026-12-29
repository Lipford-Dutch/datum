require "test_helper"

# An agent cannot see or learn of a restricted page it is not shared on,
# through any API route or MCP tool (M11). The route list is read from the
# app, so a new API route is covered here (or fails) without editing this.
class ApiRoutesAccessTest < ActionDispatch::IntegrationTest
  SECRET = "Private plans".freeze

  setup do
    @agent, @token = create_agent(members(:editor))
    @private = Page.add(created_by: members(:owner), title: SECRET)
    @jobs = create_jobs_table(parent: @private)
    @inner = Page.add(created_by: members(:owner), parent: @private, title: "Inner notes")
    add_field(@jobs.table, "Due", "date")
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @views = { "grid" => @jobs.table.default_view }.merge(%w[board calendar form].to_h { [ it, edit.create("layout" => it).view ] }) # M15
    @rule = Rules::Edit.new(members(:owner), @jobs.table).create("trigger" => "created", "action" => "set_field", "set_field" => @jobs.status.key, "set_value" => "Done").rule
    @task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: [ @jobs.roof.id ], total: 1, options: { "keys" => [] })
    Sharing.new(members(:owner), @private).restrict
    Sharing.new(members(:owner), @private).add(members(:editor), "edit") # the agent's person may see it; the agent may not
    @api_routes = Rails.application.routes.routes.filter_map do |route|
      next unless route.defaults[:controller].to_s.start_with?("api/")

      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)") ]
    end
  end

  test "every API route answers 404 for a restricted page, its table, rows and fields, until it is shared with the agent" do
    assert_operator @api_routes.size, :>=, 16
    workspace_routes = %w[/api/v1/search /api/v1/events /api/v1/members /api/v1/me /api/v1/skill.md /api/v1/openapi.json /api/v1/webhooks /api/v1/webhooks/:id /api/v1/webhooks/:webhook_id/ping]
    @api_routes.each do |verb, path|
      next if workspace_routes.include?(path)

      body = request_route(verb, path)
      next if path == "/api/v1/pages" && verb == "GET" # the tree: checked below

      if path == "/api/v1/pages" && verb == "POST"
        assert_response :not_found, "adding under a restricted page"
      else
        assert_response :not_found, "#{verb} #{path}"
        assert_equal Api::Error::NOT_FOUND, body.dig("error", "message") unless path.include?("fields/") || path.include?("views/") || path.include?("rules/") || path.include?("tasks/")
      end
      assert_no_match SECRET, response.body, "#{verb} #{path}"
      assert_no_match "Inner notes", response.body, "#{verb} #{path}"
    end
    assert_equal SECRET, @private.reload.title
    assert_equal %w[Roof Fence], @jobs.table.live_rows.order(:position).map(&:title)
    assert_equal "Price", @jobs.price.reload.name

    tree = api(:get, "/api/v1/pages", token: @token, params: { limit: 500 })
    assert_not_includes tree["data"].map { it["id"] }, @private.id
    assert_no_match SECRET, tree.to_json

    skill_res = api(:get, "/api/v1/skill.md", token: @token)
    assert_response :success
    assert_no_match SECRET, response.body
    assert_no_match "Inner notes", response.body

    Sharing.new(members(:owner), @private).add(@agent, "edit")
    @api_routes.select { it.first == "GET" && !workspace_routes.include?(it.last) }.each do |verb, path|
      request_route(verb, path)
      assert_response :success, "shared now: #{verb} #{path}"
    end
    assert_includes api(:get, "/api/v1/pages", token: @token)["data"].map { it["title"] }, SECRET
  end

  test "every MCP tool answers a restricted page as not found, and none lists it" do
    calls = {
      "read_page" => { "id" => @private.id },
      "create_page" => { "title" => "Under it", "parent_id" => @private.id },
      "update_page" => { "id" => @private.id, "title" => "Renamed" },
      "update_page_body" => { "id" => @private.id, "markdown" => "Sneaky" },
      "trash_page" => { "id" => @private.id },
      "read_table" => { "id" => @jobs.table.id },
      "duplicate_table" => { "table_id" => @jobs.table.id, "include_rows" => true },
      "add_field" => { "table_id" => @jobs.table.id, "name" => "Peek", "type" => "text" },
      "update_field" => { "id" => @jobs.price.id, "name" => "Renamed" },
      "delete_field" => { "id" => @jobs.price.id },
      "preview_formula" => { "table_id" => @jobs.table.id, "formula" => "{Price} * 2" },
      "read_task" => { "id" => @task.id },
      "list_rows" => { "table_id" => @jobs.table.id },
      "read_row" => { "id" => @jobs.roof.id },
      "create_row" => { "table_id" => @jobs.table.id, "values" => { "Name" => "Sneaky" } },
      "update_row" => { "id" => @jobs.roof.id, "values" => { "Name" => "Sneaky" } },
      "trash_row" => { "id" => @jobs.roof.id },
      "batch_rows" => { "table_id" => @jobs.table.id, "add" => [ { "values" => { "Name" => "Sneaky" } } ] },
      "create_view" => { "table_id" => @jobs.table.id, "layout" => "grid", "name" => "Peek" },
      "update_view" => { "id" => @views["grid"].id, "name" => "Peek" },
      "delete_view" => { "id" => @views["grid"].id },
      "read_board" => { "view_id" => @views["board"].id },
      "read_calendar" => { "view_id" => @views["calendar"].id, "from" => "2026-11-01", "to" => "2026-12-01" },
      "list_comments" => { "page_id" => @private.id },
      "add_comment" => { "page_id" => @private.id, "text" => "Hello" },
      "list_events" => { "table_id" => @jobs.table.id },
      "list_attachments" => { "page_id" => @private.id },
      "list_rules" => { "table_id" => @jobs.table.id },
      "create_rule" => { "table_id" => @jobs.table.id, "trigger" => "created", "action" => "set_field", "set_field" => @jobs.status.key, "set_value" => "Done" },
      "update_rule" => { "id" => @rule.id, "trigger" => "created", "action" => "set_field", "set_field" => @jobs.status.key, "set_value" => "Done" },
      "toggle_rule" => { "id" => @rule.id, "enabled" => false },
      "delete_rule" => { "id" => @rule.id },
      "list_pages" => { "parent_id" => @private.id }
    }
    assert_equal Mcp::Tools::BY_NAME.keys.sort, (calls.keys + %w[search list_members read_me]).sort, "every page/table tool is called here"
    calls.each do |tool, arguments|
      result = mcp_call(tool, arguments)
      assert result["isError"], tool
      assert_match(/There is no such (page|field|view|rule|task), or you do not have access to it\./, result.dig("content", 0, "text"), tool)
      assert_no_match SECRET, result.to_json
    end
    listed = mcp_call("list_pages", { "limit" => 500 })
    assert_not listed["isError"]
    assert_no_match SECRET, listed.to_json
    assert_equal "Roof", @jobs.roof.reload.title
  end

  # A rule's settings hold a webhook's URL, so rules are read by whoever may
  # change them, as on the Rules screen. The routes and tools are read from
  # the app: one added for rules is covered here.
  test "every rule route and MCP tool answers an agent that may only view the table as not found" do
    secret_url = "https://hooks.example/services/T0/B1/private-token"
    rule = resolving("hooks.example" => [ "93.184.216.34" ]) { create_rule(@jobs.table, trigger: "created", action: "webhook", url: secret_url) }
    @rule = rule
    routes = @api_routes.select { it.last.match?(%r{/rules(/|\z)}) }
    tools = Mcp::Tools::LIST.select { it.name.match?(/rules?\z/) }
    assert_operator routes.size, :>=, 6
    assert_operator tools.size, :>=, 5
    Sharing.new(members(:owner), @private).add(@agent, "view") # an editor, this table to view only
    viewer, viewer_token = create_agent(members(:owner), role: "viewer", name: "Reader")
    Sharing.new(members(:owner), @private).add(viewer, "edit") # a viewer never edits, whatever the share says

    [ @token, viewer_token ].each do |token|
      @token = token
      api(:get, "/api/v1/tables/#{@jobs.table.id}", token: @token)
      assert_response :success, "the table itself may be viewed"
      routes.each do |verb, path|
        request_route(verb, path)
        assert_response :not_found, "#{verb} #{path}"
        assert_no_match "private-token", response.body, "#{verb} #{path}"
      end
      tools.each do |tool|
        given = { "table_id" => @jobs.table.id, "id" => rule.id, "enabled" => false, "trigger" => "created", "action" => "set_field" }
        result = mcp_call(tool.name, given.slice(*tool.required))
        assert result["isError"], tool.name
        assert_equal 404, result.dig("structuredContent", "error", "status"), tool.name
        assert_no_match "private-token", result.to_json
      end
    end
    assert rule.reload.enabled?

    Sharing.new(members(:owner), @private).add(@agent, "edit")
    @token = Token.issue(@agent, name: "Again").token
    assert_equal secret_url, request_route("GET", "/api/v1/rules/:id").dig("data", "action_settings", "url"), "an editor reads it, as on the Rules screen"
  end

  private
    # Ids of the restricted page's things in place of each segment.
    def request_route(verb, path)
      path = path.sub(":table_id", @jobs.table.id.to_s).sub(":page_id", @private.id.to_s).sub(":rule_id", @rule.id.to_s)
      id = { "/tables/" => @jobs.table.id, "/rows/" => @jobs.roof.id, "/fields/" => @jobs.price.id, "/views/" => @views["grid"].id, "/rules/" => @rule.id, "/tasks/" => @task.id }.find { |part, _| path.include?(part) }&.last || @private.id
      path = path.sub(":id", id.to_s)
      layout = { "/board" => "board", "/calendar" => "calendar", "/form_link" => "form" }.find { |part, _| path.end_with?(part) }&.last || "grid"
      path = path.sub(":view_id", @views[layout].id.to_s)
      params =
        case verb
        when "GET" then ({ from: "2026-11-01", to: "2026-12-01" } if layout == "calendar")
        when "PUT" then { markdown: "Sneaky" }
        when "POST"
          if path.end_with?("/pages") then { title: "Under it", parent_id: @private.id }
          elsif path.end_with?("/comments") then { text: "Hi" }
          elsif path.end_with?("/fields") then { name: "Peek", type: "text" }
          elsif path.end_with?("/batch") then { add: [ { values: { "Name" => "Sneaky" } } ] }
          elsif path.end_with?("/rules") then { trigger: "created", action: "set_field", set_field: @jobs.status.key, set_value: "Done" }
          else { values: { "Name" => "Sneaky" } }
          end
        when "PATCH"
          if path.include?("/fields/") then { name: "Renamed" }
          elsif path.include?("/rows/") then { values: { "Name" => "Sneaky" } }
          elsif path.end_with?("/switch") then { enabled: false }
          elsif path.include?("/rules/") then { trigger: "created", action: "set_field", set_field: @jobs.status.key, set_value: "Done" }
          else { title: "Renamed" }
          end
        end
      api(verb.downcase.to_sym, path, token: @token, params: params)
    end

    def mcp_call(name, arguments)
      api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } })["result"]
    end
end

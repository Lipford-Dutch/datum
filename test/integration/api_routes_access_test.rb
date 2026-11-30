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
    Sharing.new(members(:owner), @private).restrict
    Sharing.new(members(:owner), @private).add(members(:editor), "edit") # the agent's person may see it; the agent may not
    @api_routes = Rails.application.routes.routes.filter_map do |route|
      next unless route.defaults[:controller].to_s.start_with?("api/")

      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)") ]
    end
  end

  test "every API route answers 404 for a restricted page, its table, rows and fields, until it is shared with the agent" do
    assert_operator @api_routes.size, :>=, 16
    @api_routes.each do |verb, path|
      next if path == "/api/v1/search"

      body = request_route(verb, path)
      next if path == "/api/v1/pages" && verb == "GET" # the tree: checked below

      if path == "/api/v1/pages" && verb == "POST"
        assert_response :not_found, "adding under a restricted page"
      else
        assert_response :not_found, "#{verb} #{path}"
        assert_equal Api::Error::NOT_FOUND, body.dig("error", "message") unless path.include?("fields/") || path.include?("views/")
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

    Sharing.new(members(:owner), @private).add(@agent, "edit")
    @api_routes.select { it.first == "GET" && it.last != "/api/v1/search" }.each do |verb, path|
      request_route(verb, path)
      assert_response :success, "shared now: #{verb} #{path}"
    end
    assert_includes api(:get, "/api/v1/pages", token: @token)["data"].map { it["title"] }, SECRET
  end

  test "every MCP tool answers a restricted page as not found, and none lists it" do
    calls = {
      "read_page" => { "id" => @private.id }, "read_table" => { "id" => @jobs.table.id },
      "list_rows" => { "table_id" => @jobs.table.id }, "read_row" => { "id" => @jobs.roof.id },
      "create_row" => { "table_id" => @jobs.table.id, "values" => { "Name" => "Sneaky" } },
      "update_row" => { "id" => @jobs.roof.id, "values" => { "Name" => "Sneaky" } },
      "add_comment" => { "page_id" => @private.id, "text" => "Hello" },
      "list_pages" => { "parent_id" => @private.id }
    }
    assert_equal Mcp::Tools::BY_NAME.keys.sort, (calls.keys + [ "search" ]).sort, "every tool but search (501) is called here"
    calls.each do |tool, arguments|
      result = mcp_call(tool, arguments)
      assert result["isError"], tool
      assert_equal Api::Error::NOT_FOUND, result.dig("content", 0, "text"), tool
      assert_no_match SECRET, result.to_json
    end
    listed = mcp_call("list_pages", { "limit" => 500 })
    assert_not listed["isError"]
    assert_no_match SECRET, listed.to_json
    assert_equal "Roof", @jobs.roof.reload.title
  end

  private
    # Ids of the restricted page's things in place of each segment.
    def request_route(verb, path)
      path = path.sub(":table_id", @jobs.table.id.to_s).sub(":page_id", @private.id.to_s)
      id = { "/tables/" => @jobs.table.id, "/rows/" => @jobs.roof.id, "/fields/" => @jobs.price.id, "/views/" => @views["grid"].id }.find { |part, _| path.include?(part) }&.last || @private.id
      path = path.sub(":id", id.to_s)
      layout = { "/board" => "board", "/calendar" => "calendar", "/form_link" => "form" }.find { |part, _| path.end_with?(part) }&.last || "grid"
      path = path.sub(":view_id", @views[layout].id.to_s)
      params =
        case verb
        when "GET" then ({ from: "2026-11-01", to: "2026-12-01" } if layout == "calendar")
        when "POST" then path.end_with?("/pages") ? { title: "Under it", parent_id: @private.id } : path.end_with?("/comments") ? { text: "Hi" } : path.end_with?("/fields") ? { name: "Peek", type: "text" } : { values: { "Name" => "Sneaky" } }
        when "PATCH" then path.include?("/fields/") ? { name: "Renamed" } : path.include?("/rows/") ? { values: { "Name" => "Sneaky" } } : { title: "Renamed" }
        end
      api(verb.downcase.to_sym, path, token: @token, params: params)
    end

    def mcp_call(name, arguments)
      api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } })["result"]
    end
end

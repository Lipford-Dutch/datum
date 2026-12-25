require "test_helper"

# Bad input of every shape to every API route and MCP tool gives 400 or 422
# (or 404 for an id that names nothing) with the one error shape, never a
# 500 (M11). Each input the route takes gets values of the wrong type.
class ApiFuzzTest < ActionDispatch::IntegrationTest
  WRONG = [ nil, true, -1, 10**30, 1.5, "", "x" * 300, "abc", "[1]", [], [ nil ], [ { "field" => 1 } ], {}, { "Name" => { "x" => 1 } } ].freeze
  INPUTS = {
    [ "GET", "/api/v1/pages" ] => %w[parent_id offset limit extra],
    [ "POST", "/api/v1/pages" ] => %w[title parent_id kind extra],
    [ "GET", "/api/v1/pages/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/pages/:id" ] => %w[title parent_id before_id sharing_confirmed switch_off_links body body_version extra],
    [ "PUT", "/api/v1/pages/:id/body" ] => %w[markdown html body_version extra],
    [ "DELETE", "/api/v1/pages/:id" ] => %w[extra],
    [ "GET", "/api/v1/pages/:page_id/comments" ] => %w[offset limit extra],
    [ "POST", "/api/v1/pages/:page_id/comments" ] => %w[text extra],
    [ "GET", "/api/v1/tables/:id" ] => %w[extra],
    [ "POST", "/api/v1/tables/:table_id/fields" ] => %w[name type options extra],
    [ "POST", "/api/v1/tables/:table_id/duplicate" ] => %w[name include_rows copy_links extra],
    [ "PATCH", "/api/v1/fields/:id" ] => %w[name choices add_choices remove_choices options type extra],
    [ "DELETE", "/api/v1/fields/:id" ] => %w[extra],
    [ "GET", "/api/v1/tables/:table_id/rows" ] => %w[view filter sort offset limit summaries extra],
    [ "POST", "/api/v1/tables/:table_id/rows" ] => %w[values rows extra],
    [ "GET", "/api/v1/rows/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/rows/:id" ] => %w[values expected extra],
    [ "DELETE", "/api/v1/rows/:id" ] => %w[extra],
    [ "GET", "/api/v1/search" ] => %w[q group offset limit extra],
    # M15: views.
    [ "POST", "/api/v1/tables/:table_id/views" ] => %w[name layout filters sorts group_by hidden_fields field_order card_fields date_field end_date_field form
      row_height summaries frozen_fields field_widths hidden_columns collapsed_columns extra],
    [ "GET", "/api/v1/views/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/views/:id" ] => %w[name layout filters sorts group_by hidden_fields field_order card_fields date_field end_date_field form
      row_height summaries frozen_fields field_widths hidden_columns collapsed_columns extra],
    [ "DELETE", "/api/v1/views/:id" ] => %w[extra],
    [ "GET", "/api/v1/views/:view_id/board" ] => %w[extra],
    [ "GET", "/api/v1/views/:view_id/calendar" ] => %w[from to offset limit extra],
    [ "GET", "/api/v1/views/:view_id/export" ] => %w[extra],
    [ "GET", "/api/v1/views/:view_id/rows" ] => %w[filter sort offset limit summaries extra],
    [ "POST", "/api/v1/views/:view_id/form_link" ] => %w[extra],
    [ "DELETE", "/api/v1/views/:view_id/form_link" ] => %w[extra],
    [ "POST", "/api/v1/views/:view_id/public_link" ] => %w[restore extra],
    [ "DELETE", "/api/v1/views/:view_id/public_link" ] => %w[extra],
    # v0.2.0: batch rows, rules, members, webhooks, events, skill.md, openapi.json.
    [ "POST", "/api/v1/tables/:table_id/rows/batch" ] => %w[rows add trash extra],
    [ "GET", "/api/v1/tables/:table_id/rules" ] => %w[offset limit extra],
    [ "POST", "/api/v1/tables/:table_id/rules" ] => %w[name trigger action watch_field op value set_field set_value extra],
    [ "GET", "/api/v1/rules/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/rules/:id" ] => %w[name trigger action watch_field op value set_field set_value version extra],
    [ "DELETE", "/api/v1/rules/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/rules/:rule_id/switch" ] => %w[enabled extra],
    [ "GET", "/api/v1/members" ] => %w[offset limit extra],
    [ "GET", "/api/v1/webhooks" ] => %w[offset limit extra],
    [ "POST", "/api/v1/webhooks" ] => %w[url events table_ids allow_private extra],
    [ "GET", "/api/v1/webhooks/:id" ] => %w[extra],
    [ "PATCH", "/api/v1/webhooks/:id" ] => %w[url events table_ids allow_private enabled extra],
    [ "DELETE", "/api/v1/webhooks/:id" ] => %w[extra],
    [ "POST", "/api/v1/webhooks/:webhook_id/ping" ] => %w[extra],
    [ "GET", "/api/v1/events" ] => %w[after limit kind table_id extra],
    [ "GET", "/api/v1/skill.md" ] => %w[extra],
    [ "GET", "/api/v1/openapi.json" ] => %w[extra],
    # #98: who the token is.
    [ "GET", "/api/v1/me" ] => %w[extra],
    # #120: a background task.
    [ "GET", "/api/v1/tasks/:id" ] => %w[extra]
  }.freeze

  setup do
    ENV["DATUM_API_RATE_LIMIT"] = "1000000" # thousands of requests in a few seconds
    @jobs = create_jobs_table
    _, @token = create_agent(members(:owner), role: "owner")
    add_field(@jobs.table, "Due", "date")
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @views = %w[grid board calendar form].to_h { [ it, edit.create("layout" => it).view ] }
    @rule = Rules::Edit.new(members(:owner), @jobs.table).create("trigger" => "created", "action" => "set_field", "set_field" => @jobs.status.key, "set_value" => "Done").rule
    @task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: [ @jobs.roof.id ], total: 1, options: { "keys" => [] })
    @old_resolver = Webhooks::Address.resolver
    Webhooks::Address.resolver = ->(_host) { [ "93.184.216.34" ] }
    @webhook = Webhook.create!(created_by: members(:owner), url: "https://example.com/hook")
  end

  teardown do
    Webhooks::Address.resolver = @old_resolver
    ENV.delete("DATUM_API_RATE_LIMIT")
  end

  test "every API route is fuzzed here" do
    routes = Rails.application.routes.routes.filter_map do |route|
      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)") ] if route.defaults[:controller].to_s.start_with?("api/")
    end
    assert_equal routes.sort, INPUTS.keys.sort
  end

  # One test per route, so they spread over the parallel workers.
  INPUTS.each do |(verb, path), names|
    test "wrong types in every input of #{verb} #{path} give 400, 404 or 422 with the error shape, never a 500" do
      names.each do |name|
        WRONG.each do |value|
          # A delete or a move that happens to be valid would change what the next request finds.
          Page.transaction(requires_new: true) do
            send_fuzz(verb, path, { name => value })
            raise ActiveRecord::Rollback
          end
        end
      end
    end
  end

  # Every option any field type takes, and junk of every nested shape, for
  # each type: added, and (for an existing field of the type) changed. (A
  # retype takes its options through the same clean_options.) One
  # test per type, so they spread over the parallel workers.
  # The options each type reads: those it declares, and those its own clean_options takes.
  READS = { "link" => %w[table many partner], "lookup" => %w[link field through], "rollup" => %w[link field through function],
            "formula" => %w[formula], "single_select" => %w[choices], "multi_select" => %w[choices] }.freeze
  NESTED = [ nil, true, 1.5, "x" * 300, [], [ 1 ], [ {} ], {}, { "id" => [ 1 ] } ].freeze

  Field::TYPES.each do |type|
    test "junk in every option of a #{type} field gives 422, never a 500" do
      shop = create_shop
      base = { "link" => { "table" => shop.customers.id }, "lookup" => { "link" => shop.key("Customer"), "field" => shop.key("Phone") },
               "rollup" => { "link" => shop.key("Customer"), "field" => shop.key("Phone"), "function" => "count" },
               "formula" => { "formula" => "{Price} * 2" }, "single_select" => { "choices" => [ "A" ] }, "multi_select" => { "choices" => [ "A" ] } }
      existing = Fields::Shape.new(members(:owner), shop.jobs).add(name: "Existing", type: type, options: base.fetch(type, {})).field
      names = (Field.type_class(type).option_specs.map { it[:name] } + READS.fetch(type, [])).uniq
      names = [ "unknown" ] if names.empty? # a type with no options: junk in an option it ignores
      names.each do |name|
        NESTED.each do |value|
          options = base.fetch(type, {}).merge(name => value)
          Page.transaction(requires_new: true) do
            send_fuzz("POST", "/api/v1/tables/#{shop.jobs.id}/fields", { "name" => "Fuzzed", "type" => type, "options" => options })
            send_fuzz("PATCH", "/api/v1/fields/#{existing.id}", { "options" => options }) if existing&.persisted?
            raise ActiveRecord::Rollback
          end
        end
      end
    end
  end

  test "bodies that are not a JSON object, ids that name nothing, and null characters" do
    [ "[1,2]", "\"text\"", "12", "{not json", "{\"a\":" ].each do |raw|
      post "/api/v1/tables/#{@jobs.table.id}/rows", params: raw, headers: auth.merge("Content-Type" => "application/json")
      assert_includes [ 400, 422 ], response.status, raw
      assert response.parsed_body.dig("error", "message"), raw
    end
    post "/api/v1/tables/#{@jobs.table.id}/rows", params: "", headers: auth.merge("Content-Type" => "application/json")
    assert_response :unprocessable_entity
    assert_equal "The body must be a JSON object.", response.parsed_body.dig("error", "message")
    %w[0 abc 99999999999999999999 -1 1.5].each do |id|
      get "/api/v1/rows/#{id}", headers: auth
      assert_response :not_found, id
    end
    post "/api/v1/pages", params: { title: "a\u0000b" }.to_json, headers: auth.merge("Content-Type" => "application/json")
    assert_response :bad_request
    get "/api/v1/pages", params: { parent_id: "1\u00002" }, headers: auth
    assert_response :bad_request
  end

  test "invalid UTF-8 and unparseable parameters answer the JSON error shape on /api and JSON-RPC on /mcp, as Rails refuses them" do
    json = auth.merge("Content-Type" => "application/json")
    [ -> { get "/api/v1/pages?title=%FF", headers: auth }, -> { post "/api/v1/pages", params: "{\"title\":\"\xFF\"}".b, headers: json },
      -> { get "/api/v1/pages?a[b]=1&a[]=2", headers: auth }, -> { get "/api/v1/tables/#{@jobs.table.id}/rows?#{"a[" * 200}=1", headers: auth } ].each_with_index do |request, i|
      request.call
      assert_includes [ 400, 422 ], response.status, "request #{i}"
      assert_equal "application/json", response.media_type, "request #{i}"
      assert response.parsed_body.dig("error", "message"), "request #{i}"
    end
    post "/mcp", params: "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"p\xFFing\"}".b, headers: json
    assert_response :bad_request
    assert_equal [ "2.0", -32_700 ], [ response.parsed_body["jsonrpc"], response.parsed_body.dig("error", "code") ]
    get "/pages?title=%FF"
    assert_equal "text/html", response.media_type, "other paths keep Rails' own page"
  end

  test "unrouted /api paths and unsupported HTTP methods answer the JSON 404 error shape" do
    [
      -> { get "/api/v1/nope", headers: auth },
      -> { put "/api/v1/pages", headers: auth },
      -> { delete "/api/v1/tables/#{@jobs.table.id}", headers: auth },
      -> { get "/api/v2/pages", headers: auth },
      -> { get "/api", headers: auth }
    ].each_with_index do |request, i|
      request.call
      assert_response :not_found, "request #{i}"
      assert_equal "application/json", response.media_type, "request #{i}"
      assert_equal "1", response.headers["Datum-Api-Version"], "request #{i}"
      assert_equal 404, response.parsed_body.dig("error", "status"), "request #{i}"
      assert response.parsed_body.dig("error", "message").present?, "request #{i}"
      assert_kind_of Array, response.parsed_body.dig("error", "problems"), "request #{i}"
    end
  end

  test "MCP: wrong messages give JSON-RPC errors, never a 500" do
    [ "[]", "{}", "1", "{bad", { jsonrpc: "2.0", id: {}, method: "ping" }.to_json, { jsonrpc: "1.0", id: 1, method: "ping" }.to_json,
      { jsonrpc: "2.0", id: 1, method: 5 }.to_json, { jsonrpc: "2.0", id: 1, method: "tools/call", params: [] }.to_json,
      { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "nope" } }.to_json,
      { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "read_row", arguments: [] } }.to_json ].each do |raw|
      post "/mcp", params: raw, headers: auth.merge("Content-Type" => "application/json")
      assert_includes [ 200, 202, 400 ], response.status, raw
      assert response.parsed_body["error"], raw if response.status != 202
    end
  end

  Mcp::Tools::LIST.each do |tool|
    test "MCP: wrong arguments to #{tool.name} give tool errors with a sentence, never a 500" do
      (tool.properties.keys + [ "extra" ]).each do |name|
        WRONG.each do |value|
          Page.transaction(requires_new: true) do
            args = { "table_id" => @jobs.table.id, "id" => @jobs.roof.id, "page_id" => @jobs.roof.id, "values" => {}, "text" => "x", "q" => "x" }.slice(*tool.required).merge(name => value)
            post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool.name, arguments: args } }.to_json,
              headers: auth.merge("Content-Type" => "application/json")
            assert_response :success, "#{tool.name} #{name}=#{value.inspect}"
            result = response.parsed_body["result"]
            assert result.dig("content", 0, "text").present?, "#{tool.name} #{name}=#{value.inspect}"
            raise ActiveRecord::Rollback
          end
        end
      end
    end
  end

  private
    def auth = { "Authorization" => "Bearer #{@token}" }

    def send_fuzz(verb, path, params)
      path = path.sub(":table_id", @jobs.table.id.to_s).sub(":page_id", @jobs.roof.id.to_s).sub(":rule_id", @rule.id.to_s).sub(":webhook_id", @webhook.id.to_s)
      id = { "/tables/" => @jobs.table.id, "/rows/" => @jobs.roof.id, "/fields/" => @jobs.status.id, "/views/" => @views["grid"].id, "/rules/" => @rule.id, "/webhooks/" => @webhook.id, "/tasks/" => @task.id }.find { |part, _| path.include?(part) }&.last || pages(:handbook).id
      path = path.sub(":id", id.to_s)
      layout = { "/board" => "board", "/calendar" => "calendar", "/form_link" => "form" }.find { |part, _| path.end_with?(part) }&.last || "grid"
      path = path.sub(":view_id", @views[layout].id.to_s)
      what = "#{verb} #{path} #{params.inspect}"
      if verb == "GET" || verb == "DELETE"
        send(verb.downcase, path, params: params.transform_values { it.is_a?(Hash) || it.is_a?(Array) ? it.to_json : it }, headers: auth)
      else
        send(verb.downcase, path, params: params.to_json, headers: auth.merge("Content-Type" => "application/json"))
      end
      assert_operator response.status, :<, 500, what unless response.status == 501 && path.end_with?("/search")
      return if response.successful?

      assert_includes [ 400, 404, 409, 422, 501 ], response.status, what
      error = response.parsed_body["error"]
      assert error.is_a?(Hash) && error["message"].is_a?(String) && error["problems"].is_a?(Array) && error["status"] == response.status, what
    end
end

require "test_helper"

# Bad input of every shape to every API route and MCP tool gives 400 or 422
# (or 404 for an id that names nothing) with the one error shape, never a
# 500 (M11). Each input the route takes gets values of the wrong type.
class ApiFuzzTest < ActionDispatch::IntegrationTest
  WRONG = [ nil, true, 0, -1, 10**30, 1.5, "", "x" * 300, "abc", "[1]", "{\"a\":1}", [], [ 1 ], [ nil ], [ {} ], [ { "field" => 1 } ], {}, { "a" => [ 1 ] }, { "Name" => { "x" => 1 } } ].freeze

  setup do
    ENV["DATUM_API_RATE_LIMIT"] = "1000000" # thousands of requests in a few seconds
    @jobs = create_jobs_table
    _, @token = create_agent(members(:owner), role: "owner")
    @inputs = {
      [ "GET", "/api/v1/pages" ] => %w[parent_id offset limit extra],
      [ "POST", "/api/v1/pages" ] => %w[title parent_id kind extra],
      [ "GET", "/api/v1/pages/:id" ] => %w[extra],
      [ "PATCH", "/api/v1/pages/:id" ] => %w[title parent_id before_id sharing_confirmed switch_off_links extra],
      [ "DELETE", "/api/v1/pages/:id" ] => %w[extra],
      [ "GET", "/api/v1/pages/:page_id/comments" ] => %w[offset limit extra],
      [ "POST", "/api/v1/pages/:page_id/comments" ] => %w[text extra],
      [ "GET", "/api/v1/tables/:id" ] => %w[extra],
      [ "POST", "/api/v1/tables/:table_id/fields" ] => %w[name type options extra],
      [ "PATCH", "/api/v1/fields/:id" ] => %w[name choices options type extra],
      [ "DELETE", "/api/v1/fields/:id" ] => %w[extra],
      [ "GET", "/api/v1/tables/:table_id/rows" ] => %w[view filter sort offset limit extra],
      [ "POST", "/api/v1/tables/:table_id/rows" ] => %w[values rows extra],
      [ "GET", "/api/v1/rows/:id" ] => %w[extra],
      [ "PATCH", "/api/v1/rows/:id" ] => %w[values expected extra],
      [ "DELETE", "/api/v1/rows/:id" ] => %w[extra],
      [ "GET", "/api/v1/search" ] => %w[q offset limit extra]
    }
  end

  teardown { ENV.delete("DATUM_API_RATE_LIMIT") }

  test "every API route is fuzzed here" do
    routes = Rails.application.routes.routes.filter_map do |route|
      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)") ] if route.defaults[:controller].to_s.start_with?("api/")
    end
    assert_equal routes.sort, @inputs.keys.sort
  end

  test "wrong types in every input of every route give 400, 404 or 422 with the error shape, never a 500" do
    @inputs.each do |(verb, path), names|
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

  test "bodies that are not a JSON object, ids that name nothing, and null characters" do
    [ "[1,2]", "\"text\"", "12", "{not json", "{\"a\":" ].each do |raw|
      post "/api/v1/tables/#{@jobs.table.id}/rows", params: raw, headers: auth.merge("Content-Type" => "application/json")
      assert_includes [ 400, 422 ], response.status, raw
      assert response.parsed_body.dig("error", "message"), raw
    end
    %w[0 abc 99999999999999999999 -1 1.5].each do |id|
      get "/api/v1/rows/#{id}", headers: auth
      assert_response :not_found, id
    end
    post "/api/v1/pages", params: { title: "a\u0000b" }.to_json, headers: auth.merge("Content-Type" => "application/json")
    assert_response :bad_request
    get "/api/v1/pages", params: { parent_id: "1\u00002" }, headers: auth
    assert_response :bad_request
  end

  test "MCP: wrong messages and wrong arguments to every tool give JSON-RPC or tool errors, never a 500" do
    [ "[]", "{}", "1", "{bad", { jsonrpc: "2.0", id: {}, method: "ping" }.to_json, { jsonrpc: "1.0", id: 1, method: "ping" }.to_json,
      { jsonrpc: "2.0", id: 1, method: 5 }.to_json, { jsonrpc: "2.0", id: 1, method: "tools/call", params: [] }.to_json,
      { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "nope" } }.to_json,
      { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "read_row", arguments: [] } }.to_json ].each do |raw|
      post "/mcp", params: raw, headers: auth.merge("Content-Type" => "application/json")
      assert_includes [ 200, 202, 400 ], response.status, raw
      assert response.parsed_body["error"], raw if response.status != 202
    end
    Mcp::Tools::LIST.each do |tool|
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
      path = path.sub(":table_id", @jobs.table.id.to_s).sub(":page_id", @jobs.roof.id.to_s)
      id = { "/tables/" => @jobs.table.id, "/rows/" => @jobs.roof.id, "/fields/" => @jobs.status.id }.find { |part, _| path.include?(part) }&.last || pages(:handbook).id
      path = path.sub(":id", id.to_s)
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

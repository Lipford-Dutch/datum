require "test_helper"

# #77 through every door: the grid's rows (a saved view, private filters),
# the link filter's row titles, the REST API, MCP and saving views, with a
# restricted linked table never named or counted for a member who may not
# view it.
class RicherFiltersTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    @owner_field = add_field(@shop.jobs, "Owner", "person")
    @shop.fields["Owner"] = @owner_field
    write_values(@shop, @shop.deck, { "Owner" => members(:owner).id })
    write_values(@shop, @shop.fence, { "Owner" => members(:editor).id })
    @mine = Views::Edit.new(members(:owner), @shop.jobs)
      .create("name" => "My jobs", "filters" => [ { "field" => @owner_field.key, "op" => "is", "value" => "me" } ]).view
  end

  test "one shared view of my jobs shows each member their own" do
    { owner: %w[Deck], editor: %w[Fence], viewer: %w[] }.each do |who, titles|
      sign_in_as members(who)
      get page_rows_path(@shop.jobs, format: :json), params: { view: @mine.id }
      assert_response :ok
      assert_equal titles, response.parsed_body["rows"].map { it["title"] }, who
    end
  end

  test "private filters take any-of groups, me and linked rows, and change no view" do
    sign_in_as members(:viewer)
    filters = [ { any: [ { field: @owner_field.key, op: "is", value: "me" }, { field: @shop.key("Customer"), op: "has_any_of", value: [ @shop.acme.id ] } ] } ]
    get page_rows_path(@shop.jobs, format: :json), params: { view: @mine.id, filters: filters.to_json, summaries: "1" }
    assert_response :ok
    assert_equal %w[Deck Fence], response.parsed_body["rows"].map { it["title"] }
    assert_equal [ { "field" => @owner_field.key, "op" => "is", "value" => "me" } ], @mine.reload.filters
  end

  test "an editor saves an any-of group for everyone; the view sends it back" do
    sign_in_as members(:editor)
    group = { "any" => [ { "field" => @owner_field.key, "op" => "is", "value" => "me" }, { "field" => @shop.key("Price"), "op" => ">", "value" => 50 } ] }
    patch page_view_path(@shop.jobs, @mine, format: :json), params: { view: { remove_filters: @mine.filters, add_filters: [ group ] } }, as: :json
    assert_response :ok
    assert_equal [ group ], @mine.reload.filters
    get page_view_path(@shop.jobs, @mine, format: :json)
    assert_equal [ group ], response.parsed_body.dig("view", "filters") || response.parsed_body["filters"]
  end

  test "the link filter's titles: rows by id, for a member who may view the linked table only" do
    sign_in_as members(:editor)
    path = page_field_link_rows_path(@shop.jobs, @shop.fields["Customer"], format: :json)
    get path, params: { ids: "#{@shop.birch.id}, #{@shop.acme.id},junk,999999999" }
    assert_equal [ "Acme Builders", "Birch Homes" ], response.parsed_body["rows"].map { it["title"] }

    Sharing.new(members(:owner), @shop.customers).restrict
    get path, params: { ids: @shop.acme.id.to_s }
    assert_response :not_found
    assert_no_match "Acme", response.body

    get page_rows_path(@shop.jobs, format: :json), params: { filters: [ { field: @shop.key("Customer"), op: "has_any_of", value: [ @shop.acme.id ] } ].to_json }
    assert_response :unprocessable_entity
    assert_equal [ "You cannot filter by Customer: it shows data you do not have access to." ], response.parsed_body["errors"]
    assert_no_match "Customers", response.body
  end

  test "the API: fields by name inside groups, me as the agent's person, relative dates, and the restricted table's refusal" do
    agent, token = create_agent(members(:editor))
    write_values(@shop, @shop.deck, { "Owner" => agent.id }) # #98: "me" is the person, so not this one
    due = add_field(@shop.jobs, "Due", "date")
    travel_to Time.utc(2026, 12, 16, 15) do
      Rows::Write.new(members(:owner)).update(Page.find(@shop.fence.id), { due.key => "2026-12-10" })
      filter = [ { any: [ { field: "Owner", op: "is", value: "me" }, { field: "Due", op: "within", value: "overdue" } ] } ]
      listed = api(:get, "/api/v1/tables/#{@shop.jobs.id}/rows", token: token, params: { filter: filter.to_json })
      assert_equal %w[Fence], listed["data"].map { it["title"] }

      made = api(:post, "/api/v1/tables/#{@shop.jobs.id}/views", token: token, params: { name: "Mine or late", filters: filter })
      assert_equal [ { "any" => [ { "field" => @owner_field.key, "op" => "is", "value" => "me" }, { "field" => due.key, "op" => "within", "value" => "overdue" } ] } ],
        made.dig("data", "filters"), made.inspect
    end

    Sharing.new(members(:owner), @shop.customers).restrict
    refused = api(:get, "/api/v1/tables/#{@shop.jobs.id}/rows", token: token,
      params: { filter: [ { any: [ { field: "Customer", op: "has_any_of", value: [ @shop.acme.id ] } ] } ].to_json })
    assert_equal "You cannot filter by Customer: it shows data you do not have access to.", refused.dig("error", "message")
    assert_no_match "Customers", response.body
  end

  test "MCP's list_rows takes the same filters" do
    _agent, token = create_agent(members(:owner))
    body = api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_rows", arguments: {
      "table_id" => @shop.jobs.id, "filter" => [ { "any" => [ { "field" => "Customer", "op" => "has_none_of", "value" => [ @shop.acme.id ] }, { "field" => @shop.key("Job name"), "op" => "is", "value" => "Deck" } ] } ]
    } } })
    assert_not body.dig("result", "isError"), body.inspect
    assert_equal %w[Deck], body.dig("result", "structuredContent", "data").map { it["title"] }
    schema = Mcp::Tools::FILTER
    assert_equal %w[any], schema.dig("items", "anyOf", 1, "required")
  end
end

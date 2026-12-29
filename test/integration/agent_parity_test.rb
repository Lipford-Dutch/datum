require "test_helper"

# #98: an agent can do what a person does in the grid, and "me" is the
# person it works for. Through REST and MCP alike: "me" in a view or a
# filter, who the token is (GET /api/v1/me), a select's choices edited
# without blanking rows, a view's row height, totals, frozen fields, widths
# and board columns, a view's totals read, and several rows trashed at once.
class AgentParityTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @person = add_field(@jobs.table, "Lead", "person")
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @person.key => members(:editor).id })
    write.update(@jobs.fence, { @person.key => members(:owner).id })
    @mine = Views::Edit.new(members(:editor), @jobs.table)
      .create("name" => "My jobs", "filters" => [ { "field" => @person.key, "op" => "is", "value" => "me" } ]).view
    @agent, @token = create_agent(members(:editor))
    @table = "/api/v1/tables/#{@jobs.table.id}"
  end

  # --- "me" ---

  test "an agent reading its person's \"My jobs\" view gets what its person gets, through REST and MCP" do
    as_person = Rows::Query.new(@jobs.table, member: members(:editor), filters: @mine.filters).result.rows.map(&:title)
    assert_equal %w[Roof], as_person

    listed = api(:get, "#{@table}/rows", token: @token, params: { view: @mine.id })
    assert_equal as_person, listed["data"].map { it["title"] }
    assert_equal as_person, api(:get, "/api/v1/views/#{@mine.id}/rows", token: @token)["data"].map { it["title"] }
    sent = api(:get, "#{@table}/rows", token: @token, params: { filter: [ { field: "Lead", op: "is", value: "me" } ].to_json })
    assert_equal as_person, sent["data"].map { it["title"] }
    assert_equal as_person, call("list_rows", "table_id" => @jobs.table.id, "view" => @mine.id).dig("structuredContent", "data").map { it["title"] }
  end

  test "\"me\" is never the agent itself, and everything else about the agent stays the agent" do
    Rows::Write.new(members(:owner)).update(@jobs.fence, { @person.key => @agent.id })
    sent = api(:get, "#{@table}/rows", token: @token, params: { filter: [ { field: "Lead", op: "is_any_of", value: [ "me" ] } ].to_json })
    assert_equal %w[Roof], sent["data"].map { it["title"] }

    api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Price" => 99 } })
    assert_response :success
    assert_equal @agent.id, Event.where(page_id: @jobs.roof.id).order(:id).last.member_id, "the change log names the agent"
  end

  test "an agent whose person is gone is \"me\" itself" do
    @agent.owner = nil # an inactive agent reads nothing, so its person's access reads here
    query = Rows::Query.new(Page.find(@jobs.table.id), member: @agent, access: Access.new(members(:editor)), filters: @mine.filters)
    Rows::Write.new(members(:owner)).update(@jobs.fence, { @person.key => @agent.id })
    assert_equal %w[Fence], query.result.rows.map(&:title)
  end

  # --- GET /api/v1/me ---

  test "GET /api/v1/me and read_me say who the token is and whom it works for, with no email address" do
    me = api(:get, "/api/v1/me", token: @token)
    assert_response :success
    assert_equal({ "id" => @agent.id, "name" => "Sync bot", "kind" => "agent", "role" => "editor",
                   "owner" => { "id" => members(:editor).id, "name" => "Eddie Editor" } }, me["data"])
    assert_no_match "@example.com", response.body
    assert_equal me["data"], call("read_me").dig("structuredContent", "data")
    get "/api/v1/skill.md", headers: { "Authorization" => "Bearer #{@token}" }
    assert_match "**Works for:** Eddie Editor", response.body
  end

  # --- choices ---

  test "a choice list that leaves a choice out is refused, naming it and its rows, and changes nothing" do
    other = add_field(@jobs.table, "Size", "single_select", { "choices" => %w[Small Large] })
    refused = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { name: "Stage", choices: %w[Open Waiting] })
    assert_response :unprocessable_entity
    assert_equal "This would remove Done (1 row). Send remove_choices: true to remove them, or use add_choices to add without sending the list.",
      refused.dig("error", "problems", 0, "message")
    assert_equal [ "Status", %w[Open Done] ], [ @jobs.status.reload.name, @jobs.status.value_type.choices.map { it["name"] } ]
    assert_equal @jobs.done, @jobs.fence.reload.values[@jobs.status.key]

    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => @jobs.done })
    two = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { choices: [ "Waiting" ] })
    assert_equal "This would remove Open (no rows) and Done (2 rows). Send remove_choices: true to remove them, or use add_choices to add without sending the list.",
      two.dig("error", "problems", 0, "message")

    removed = api(:patch, "/api/v1/fields/#{other.id}", token: @token, params: { choices: %w[Small], remove_choices: true })
    assert_response :success
    assert_equal %w[Small], removed.dig("data", "options", "choices").map { it["name"] }
  end

  test "a refused list rewrites no formula, and an accepted one says which it rewrote even with a rename" do
    formula = add_field(@jobs.table, "Is open", "formula", { "formula" => %(IF({Status} = "Open", 1, 0)) })
    renamed = [ { id: @jobs.open, name: "Started" } ]
    api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { name: "Stage", choices: renamed })
    assert_response :unprocessable_entity
    assert_equal %(IF({Status} = "Open", 1, 0)), formula.reload.value_type.display, "a refused request changes no formula"
    assert_equal [ "Status", %w[Open Done] ], [ @jobs.status.reload.name, @jobs.status.value_type.choices.map { it["name"] } ]

    done = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { name: "Stage", choices: renamed, remove_choices: true })
    assert_response :success, done.inspect
    assert_equal [ "Is open" ], done["updated_formulas"], "kept through the rename that follows"
    assert_equal %(IF({Stage} = "Started", 1, 0)), formula.reload.value_type.display
  end

  test "remove_choices: true removes them as before, and the rows lose that value" do
    done = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { choices: %w[Open], remove_choices: true })
    assert_response :success
    assert_equal %w[Open], done.dig("data", "options", "choices").map { it["name"] }
    assert_nil @jobs.fence.reload.values[@jobs.status.key]
    assert_equal @jobs.open, @jobs.roof.reload.values[@jobs.status.key]
  end

  test "add_choices adds to the end, leaves a name the field has alone and says so, and keeps every row" do
    open, done = @jobs.open, @jobs.done
    added = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token,
      params: { name: "Stage", add_choices: [ "Waiting", { name: "Blocked", color: "red" }, "OPEN", "Cafe\u0301" ] })
    assert_response :success, added.inspect
    choices = added.dig("data", "options", "choices")
    assert_equal [ "Open", "Done", "Waiting", "Blocked", "Cafe\u0301" ], choices.map { it["name"] }
    assert_equal [ open, done ], choices.first(2).map { it["id"] }
    assert_equal "red", choices[3]["color"]
    assert_equal [ { "name" => "OPEN", "message" => "Status already has a choice called Open." } ], added["skipped"], "kept when the field is also renamed"
    assert_equal open, @jobs.roof.reload.values[@jobs.status.key]

    again = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { add_choices: [ "cafe\u0301" ] })
    assert_equal 5, again.dig("data", "options", "choices").size, "accents however encoded, capitals ignored"
  end

  test "add_choices with choices, or remove_choices alone, is refused" do
    both = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { choices: %w[Open Done], add_choices: %w[Waiting] })
    assert_response :unprocessable_entity
    assert_match "not both", both.dig("error", "message")
    api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { remove_choices: true })
    assert_response :unprocessable_entity
    api(:patch, "/api/v1/fields/#{@jobs.price.id}", token: @token, params: { add_choices: %w[Waiting] })
    assert_response :unprocessable_entity
    assert_equal %w[Open Done], @jobs.status.reload.value_type.choices.map { it["name"] }
  end

  test "MCP update_field refuses a list that removes, adds with add_choices, and says so in its description" do
    tool = Mcp::Tools::BY_NAME["update_field"]
    assert tool.annotations["destructiveHint"]
    assert_includes tool.properties.keys, "add_choices"
    assert_includes tool.properties.keys, "remove_choices"

    refused = call("update_field", "id" => @jobs.status.id, "choices" => %w[Open])
    assert refused["isError"]
    assert_match "This would remove Done (1 row)", refused.dig("content", 0, "text")
    added = call("update_field", "id" => @jobs.status.id, "add_choices" => %w[Waiting])
    assert_not added["isError"], added.inspect
    assert_equal %w[Open Done Waiting], added.dig("structuredContent", "data", "options", "choices").map { it["name"] }
  end

  # --- view settings ---

  test "a view's row height, totals, frozen fields and widths are set and read through the API, checked by the view" do
    view = @jobs.table.default_view
    changed = api(:patch, "/api/v1/views/#{view.id}", token: @token,
      params: { row_height: "tall", summaries: { "Price" => "avg" }, frozen_fields: 2, field_widths: { "Price" => 240 } })
    assert_response :success, changed.inspect
    data = api(:get, "/api/v1/views/#{view.id}", token: @token)["data"]
    assert_equal [ "tall", { @jobs.price.key => "avg" }, 2, { @jobs.price.key => 240 } ], data.values_at("row_height", "summaries", "frozen_fields", "field_widths")

    api(:patch, "/api/v1/views/#{view.id}", token: @token, params: { row_height: "huge" })
    assert_response :unprocessable_entity
    bad = api(:patch, "/api/v1/views/#{view.id}", token: @token, params: { summaries: { "Status" => "sum" } })
    assert_response :unprocessable_entity
    assert_match "Status", bad.dig("error", "message")
    api(:patch, "/api/v1/views/#{view.id}", token: @token, params: { frozen_fields: 40 })
    assert_response :unprocessable_entity
    assert_equal "tall", view.reload.row_height
  end

  test "a board's columns are hidden and collapsed by choice name or id, and MCP's view tools take every setting" do
    board = api(:post, "#{@table}/views", token: @token, params: { layout: "board", group_by: { field: "Status" }, hidden_columns: [ "Done" ], collapsed_columns: [ "none" ] })
    assert_response :created, board.inspect
    assert_equal [ [ @jobs.done ], [ "none" ] ], board["data"].values_at("hidden_columns", "collapsed_columns")
    api(:patch, "/api/v1/views/#{board["data"]["id"]}", token: @token, params: { hidden_columns: [ "Nope" ] })
    assert_response :unprocessable_entity

    %w[row_height summaries frozen_fields field_widths hidden_columns collapsed_columns].each do |setting|
      assert_includes Mcp::Tools::BY_NAME["create_view"].properties.keys, setting
      assert_includes Mcp::Tools::BY_NAME["update_view"].properties.keys, setting
    end
    made = call("create_view", "table_id" => @jobs.table.id, "row_height" => "compact", "frozen_fields" => 1)
    assert_not made["isError"], made.inspect
    assert_equal [ "compact", 1 ], made.dig("structuredContent", "data").values_at("row_height", "frozen_fields")
  end

  # --- totals ---

  test "a view's totals come with its rows when asked, worked out as the grid's summary bar does" do
    view = @jobs.table.default_view
    Views::Edit.new(members(:owner), @jobs.table).update(view, "summaries" => { @jobs.price.key => "max" })
    listed = api(:get, "/api/v1/views/#{view.id}/rows", token: @token, params: { summaries: true })
    assert_response :success
    assert_equal({ "fn" => "max", "value" => 1200 }, listed.dig("summaries", @jobs.price.key))
    assert_equal({ "fn" => "count", "value" => 2 }, listed.dig("summaries", @jobs.name.key))
    assert_nil api(:get, "/api/v1/views/#{view.id}/rows", token: @token)["summaries"], "only when asked"

    plain = api(:get, "#{@table}/rows", token: @token, params: { summaries: "true", filter: [ { field: "Status", op: "is", value: "Open" } ].to_json })
    assert_equal({ "fn" => "sum", "value" => 1200 }, plain.dig("summaries", @jobs.price.key), "a table's defaults, over the rows matched")
    assert_equal({ "fn" => "max", "value" => 1200 }, call("list_rows", "table_id" => @jobs.table.id, "view" => view.id, "summaries" => true).dig("structuredContent", "summaries", @jobs.price.key))
  end

  test "totals leave out a field whose values the agent may not see" do
    shop = create_shop
    Sharing.new(members(:owner), shop.customers).restrict
    listed = api(:get, "/api/v1/tables/#{shop.jobs.id}/rows", token: @token, params: { summaries: true })
    assert_response :success
    assert_equal 2, listed.dig("summaries", shop.key("Job name"), "value")
    assert_not listed["summaries"].key?(shop.key("Customer phone"))
    assert_equal [ { "hidden" => 1 } ] * 2, listed.fetch("data").map { it.dig("values", shop.key("Customer phone")) }
  end

  # --- trash in a batch ---

  test "a batch trashes several rows through the write path, names a row it cannot trash, and replays on a retry" do
    extra = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Shed" }).row
    other = create_jobs_table(title: "Other")
    headers = { "Idempotency-Key" => "trash-1" }
    body = { trash: [ @jobs.roof.id, extra.id, other.roof.id ] }
    first = api(:post, "#{@table}/rows/batch", token: @token, params: body, headers: headers)
    assert_response :success, first.inspect
    assert_equal [ @jobs.roof.id, extra.id ], first.dig("data", "trashed")
    assert_equal [ { "row_id" => other.roof.id, "message" => "This is not a row of this table." } ], first.dig("data", "refused")
    assert @jobs.roof.reload.trashed?
    assert_not other.roof.reload.trashed?
    assert_equal 2, Event.where(kind: "row.deleted", member_id: @agent.id).count

    again = api(:post, "#{@table}/rows/batch", token: @token, params: body, headers: headers)
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first["data"], again["data"]
    assert_equal 2, Event.where(kind: "row.deleted", member_id: @agent.id).count

    retried = api(:post, "#{@table}/rows/batch", token: @token, params: { trash: [ @jobs.roof.id ] })
    assert_equal [ [ @jobs.roof.id ], [] ], retried["data"].values_at("trashed", "refused"), "a row already in the trash stays there"
  end

  test "a batch refuses a row both changed and trashed, and batch_rows trashes through MCP and is destructive" do
    api(:post, "#{@table}/rows/batch", token: @token, params: { rows: [ { id: @jobs.roof.id, values: { "Price" => 1 } } ], trash: [ @jobs.roof.id ] })
    assert_response :unprocessable_entity
    assert_not @jobs.roof.reload.trashed?

    assert Mcp::Tools::BY_NAME["batch_rows"].annotations["destructiveHint"]
    done = call("batch_rows", "table_id" => @jobs.table.id, "trash" => [ @jobs.fence.id ])
    assert_not done["isError"], done.inspect
    assert_equal [ @jobs.fence.id ], done.dig("structuredContent", "data", "trashed")
    assert @jobs.fence.reload.trashed?
  end

  private
    def call(name, arguments = {})
      api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } })["result"]
    end
end

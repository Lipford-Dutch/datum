require "test_helper"

# M15: views through the API, with fields named by name or key: a board's
# columns, a calendar's month, a view as CSV, and a form's public link that
# the public can send, all through the objects the web uses; a viewer agent
# changes nothing, and a stranger gets 401.
class ApiViewsTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @due.key => "2026-11-10" })
    _, @token = create_agent(members(:owner), role: "editor")
    _, @viewer = create_agent(members(:owner), role: "viewer", name: "Reader")
  end

  test "an agent adds a board, a calendar and a grid by field names, and reads their columns, month and CSV" do
    board = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token,
      params: { layout: "board", name: "By status", group_by: { field: "Status" }, card_fields: [ "Price" ] })
    assert_response :created
    assert_equal [ "board", @jobs.status.key, [ @jobs.price.key ] ], [ board["data"]["layout"], board["data"]["group_by"]["field"], board["data"]["card_fields"] ]

    columns = api(:get, "/api/v1/views/#{board["data"]["id"]}/board", token: @token)["data"]["columns"]
    assert_equal [ [ "Open", 1, [ "Roof" ] ], [ "Done", 1, [ "Fence" ] ], [ "No value", 0, [] ] ], columns.map { [ it["name"], it["count"], it["rows"].map { it["title"] } ] }

    calendar = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token, params: { layout: "calendar", date_field: "Due" })
    month = api(:get, "/api/v1/views/#{calendar["data"]["id"]}/calendar", token: @token, params: { from: "2026-11-01", to: "2026-12-01" })
    assert_equal [ [ "Roof" ], 1 ], [ month["data"].map { it["title"] }, month["total"] ]
    assert_equal 0, api(:get, "/api/v1/views/#{calendar["data"]["id"]}/calendar", token: @token, params: { from: "2026-12-01", to: "2027-01-01" })["total"]

    grid = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token,
      params: { name: "Dear first", sorts: [ { field: "Price", direction: "desc" } ], hidden_fields: [ "Due" ] })
    assert_equal "grid", grid["data"]["layout"]
    get "/api/v1/views/#{grid["data"]["id"]}/export", headers: { "Authorization" => "Bearer #{@token}" }
    assert_equal "1", response.headers["Datum-Api-Version"]
    assert_equal "text/csv", response.media_type
    assert_equal "\uFEFFName,Price,Status\nRoof,1200.00,Open\nFence,450.50,Done\n", response.body

    renamed = api(:patch, "/api/v1/views/#{grid["data"]["id"]}", token: @token, params: { name: "Priciest first" })
    assert_equal "Priciest first", renamed["data"]["name"]
    assert_equal "Priciest first", api(:get, "/api/v1/views/#{grid["data"]["id"]}", token: @token)["data"]["name"]
    assert_equal({ "id" => grid["data"]["id"], "deleted" => true }, api(:delete, "/api/v1/views/#{grid["data"]["id"]}", token: @token)["data"])
  end

  test "a form's public link is switched on through the API, takes a row from the public, and is switched off" do
    form = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token, params: { layout: "form", name: "Requests" })["data"]
    api(:patch, "/api/v1/views/#{form["id"]}", token: @token, params: { form: { field: { key: "Name", label: "What needs doing?", required: true } } })
    assert_response :success

    link = api(:post, "/api/v1/views/#{form["id"]}/form_link", token: @token)["data"]
    assert_response :created
    assert_match %r{\Ahttp://www.example.com/public/form\?token=}, link["url"]
    assert api(:get, "/api/v1/views/#{form["id"]}", token: @token)["data"]["form_link"]
    post link["url"], params: { values: { @jobs.name.key => "Leaky tap" } }
    assert_response :see_other
    assert @jobs.table.live_rows.exists?(title: "Leaky tap")

    api(:delete, "/api/v1/views/#{form["id"]}/form_link", token: @token)
    get link["url"]
    assert_response :not_found
  end

  test "a view's public link (#103) is made through the API, opens the view signed out, and is switched off" do
    view = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token,
      params: { name: "Open", filters: [ { field: "Status", op: "is", value: "Open" } ] })["data"]
    assert_equal false, view["public_link"]

    link = api(:post, "/api/v1/views/#{view["id"]}/public_link", token: @token)["data"]
    assert_response :created
    assert_equal({ "id" => view["id"], "public_link" => true }, link.except("url"))
    assert_match %r{\Ahttp://www.example.com/public/views/#{view["id"]}\?token=}, link["url"]
    assert api(:get, "/api/v1/views/#{view["id"]}", token: @token)["data"]["public_link"]
    listed = api(:get, "/api/v1/tables/#{@jobs.table.id}", token: @token)["data"]["views"].find { it["id"] == view["id"] }
    assert_equal [ true, false ], listed.values_at("public_link", "form_link"), "the table's list of views says so too"
    get link["url"]
    assert_response :success
    assert_includes response.body, "Roof"
    assert_not_includes response.body, "Fence"

    assert_equal({ "id" => view["id"], "public_link" => false }, api(:delete, "/api/v1/views/#{view["id"]}/public_link", token: @token)["data"])
    get link["url"]
    assert_response :not_found

    form = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token, params: { layout: "form" })["data"]
    api(:post, "/api/v1/views/#{form["id"]}/public_link", token: @token)
    assert_response :not_found, "a form has its own link"
    lead = add_field(@jobs.table, "Lead", "person")
    grouped = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token, params: { group_by: { field: lead.key } })["data"]
    refused = api(:post, "/api/v1/views/#{grouped["id"]}/public_link", token: @token)
    assert_response :unprocessable_entity
    assert_equal "It groups rows by Lead, which shows member names. A public link never does.", refused.dig("error", "problems", 0, "message")
    api(:post, "/api/v1/views/#{view["id"]}/public_link", token: @viewer)
    assert_response :not_found
  end

  test "a viewer agent reads views but changes none; a stranger gets 401; bad settings are sentences" do
    view = @jobs.table.default_view
    assert_equal view.id, api(:get, "/api/v1/views/#{view.id}", token: @viewer)["data"]["id"]
    api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @viewer, params: { layout: "board" })
    assert_response :not_found
    api(:patch, "/api/v1/views/#{view.id}", token: @viewer, params: { name: "Mine" })
    assert_response :not_found
    api(:get, "/api/v1/views/#{view.id}", token: nil)
    assert_response :unauthorized

    body = api(:post, "/api/v1/tables/#{@jobs.table.id}/views", token: @token, params: { layout: "board", group_by: { field: "Colour" } })
    assert_response :unprocessable_entity
    assert_equal "This table has no field \"Colour\".", body["error"]["problems"].first["message"]
    body = api(:patch, "/api/v1/views/#{view.id}", token: @token, params: { layout: "board" })
    assert_equal "A view's layout is fixed when it is made.", body["error"]["problems"].first["message"]
    api(:get, "/api/v1/views/#{view.id}/board", token: @token)
    assert_response :not_found, "a grid has no board"
  end
end

require "test_helper"

# The REST API (M11) as an agent sees it: pages, a table, its fields and
# rows, comments, through the same objects as the web, with fields named by
# key or name and one error shape.
class ApiTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @agent, @token = create_agent(members(:editor))
    @table = "/api/v1/tables/#{@jobs.table.id}"
  end

  test "duplicating a table: the copy at once, its rows by a task, under the access rule the web has" do
    copied = api(:post, "#{@table}/duplicate", token: @token, params: { name: "Jobs copy", include_rows: true })
    assert_response :created
    copy = Page.find(copied.dig("data", "id"))
    assert_equal [ "Jobs copy", "table", %w[Name Price Status] ], [ copy.title, copied.dig("data", "kind"), copied.dig("data", "fields").map { it["name"] } ]
    assert_equal [ "duplicate", "queued", 2, 2 ], copied["task"].values_at("kind", "state", "total", "rows")
    assert_equal [], copied["left_out"]
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal %w[Roof Fence], copy.live_rows.ordered.map(&:title)

    bare = api(:post, "#{@table}/duplicate", token: @token, params: {})
    assert_response :created
    assert_equal [ "Copy of Jobs", nil ], [ bare.dig("data", "title"), bare["task"] ]

    api(:post, "#{@table}/duplicate", token: @token, params: { include_rows: "yes" })
    assert_response :unprocessable_entity
    api(:post, "#{@table}/duplicate", token: @token, params: { rows: true })
    assert_response :unprocessable_entity

    Sharing.new(members(:owner), @jobs.table).restrict
    api(:post, "#{@table}/duplicate", token: @token, params: {})
    assert_response :not_found
    _, viewer_token = create_agent(members(:owner), role: "viewer", name: "Reader")
    api(:post, "/api/v1/tables/#{copy.id}/duplicate", token: viewer_token, params: {})
    assert_response :not_found
  end

  test "every answer carries the API version" do
    api(:get, "/api/v1/pages", token: @token)
    assert_equal "1", response.headers["Datum-Api-Version"]
    api(:get, "/api/v1/pages/0", token: @token)
    assert_equal "1", response.headers["Datum-Api-Version"]
  end

  test "pages: the tree, one page with its body, add, rename, move and trash" do
    tree = api(:get, "/api/v1/pages", token: @token)
    assert_response :success
    assert_equal tree["data"].size, tree["total"]
    assert_includes tree["data"].map { it["title"] }, "Jobs"
    assert_not_includes tree["data"].map { it["kind"] }, "row"

    added = api(:post, "/api/v1/pages", token: @token, params: { title: "Site notes", parent_id: pages(:projects).id })
    assert_response :created
    page = Page.find(added.dig("data", "id"))
    assert_equal [ "Site notes", pages(:projects).id, @agent.id ], [ page.title, page.parent_id, page.created_by_id ]

    children = api(:get, "/api/v1/pages", token: @token, params: { parent_id: pages(:projects).id })
    assert_includes children["data"].map { it["id"] }, page.id

    table = api(:post, "/api/v1/pages", token: @token, params: { title: "Crews", kind: "table" })
    assert_equal "table", table.dig("data", "kind")
    assert Page.find(table.dig("data", "id")).primary_field, "a table comes with its primary field"

    api(:patch, "/api/v1/pages/#{page.id}", token: @token, params: { title: "Site visits" })
    assert_equal "Site visits", page.reload.title
    api(:patch, "/api/v1/pages/#{page.id}", token: @token, params: { parent_id: nil })
    assert_response :success
    assert_nil page.reload.parent_id

    api(:patch, "/api/v1/pages/#{@jobs.roof.id}", token: @token, params: { title: "Roof repair" })
    assert_equal "Roof repair", @jobs.roof.reload.title, "a row's title goes through Rows::Write"

    body = api(:delete, "/api/v1/pages/#{page.id}", token: @token)
    assert_response :success
    assert page.reload.trashed?
    assert body.dig("data", "id")
    api(:get, "/api/v1/pages/#{page.id}", token: @token)
    assert_response :not_found
  end

  test "a page's body comes as HTML and text, with no signed ids" do
    page = pages(:handbook)
    page.update!(body: %(<p>Ask <action-text-attachment sgid="#{members(:owner).attachable_sgid}" content-type="#{Mentions::CONTENT_TYPE}"></action-text-attachment> first.</p>))
    body = api(:get, "/api/v1/pages/#{page.id}", token: @token)
    assert_equal "Ask [@Olive Owner] first.", body.dig("data", "body", "text").squish
    assert_no_match "sgid", body.dig("data", "body", "html")
  end

  test "a move that changes who can see the page needs sharing_confirmed" do
    Sharing.new(members(:owner), pages(:projects)).restrict
    Sharing.new(members(:owner), pages(:projects)).add(@agent, "edit") # shares apply to agents as to people
    body = api(:patch, "/api/v1/pages/#{pages(:handbook).id}", token: @token, params: { parent_id: pages(:projects).id })
    assert_response :unprocessable_entity
    assert_match "changes who can see it", body.dig("error", "message")
    assert_match "sharing_confirmed", body.dig("error", "message")
    assert_nil pages(:handbook).reload.parent_id

    api(:patch, "/api/v1/pages/#{pages(:handbook).id}", token: @token, params: { parent_id: pages(:projects).id, sharing_confirmed: true })
    assert_response :success
    assert_equal pages(:projects).id, pages(:handbook).reload.parent_id
  end

  test "a select's choices sent back by name with one added: every row keeps its value (#92)" do
    body = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { choices: %w[Open Done Waiting] })
    assert_response :success
    assert_equal %w[Open Done Waiting], body.dig("data", "options", "choices").map { it["name"] }
    assert_equal @jobs.open, body.dig("data", "options", "choices").first["id"]
    assert_equal @jobs.open, @jobs.roof.reload.values[@jobs.status.key]
    assert @jobs.fence.reload.values[@jobs.status.key].present?
    filled = api(:get, "#{@table}/rows", token: @token, params: { filter: [ { field: "Status", op: "is_not_empty" } ].to_json })
    assert_equal 2, filled["total"]
  end

  test "a table with its fields and views; fields added, changed and deleted through Fields::Shape" do
    body = api(:get, @table, token: @token)
    assert_equal %w[Name Price Status], body.dig("data", "fields").map { it["name"] }
    assert_equal [ "All rows" ], body.dig("data", "views").map { it["name"] }
    assert body.dig("data", "fields").all? { it["key"].start_with?("f") }

    added = api(:post, "#{@table}/fields", token: @token, params: { name: "Qty", type: "number" })
    assert_response :created
    qty = Field.find(added.dig("data", "id"))
    api(:patch, "/api/v1/fields/#{qty.id}", token: @token, params: { name: "Quantity" })
    assert_equal "Quantity", qty.reload.name
    api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { choices: [ { id: @jobs.open, name: "Open" }, "Waiting" ], remove_choices: true })
    assert_equal %w[Open Waiting], @jobs.status.reload.value_type.choices.map { it["name"] }
    api(:patch, "/api/v1/fields/#{qty.id}", token: @token, params: { type: "text" })
    assert_equal "text", qty.reload.type
    formula = api(:post, "#{@table}/fields", token: @token, params: { name: "Twice", type: "formula", options: { formula: "{Price} * 2" } })
    assert_response :created
    assert_equal "number", formula.dig("data", "options", "result_type")

    refused = api(:post, "#{@table}/fields", token: @token, params: { name: "Price", type: "text" })
    assert_response :unprocessable_entity
    assert_equal "This table already has a field called Price.", refused.dig("error", "message")

    api(:delete, "/api/v1/fields/#{qty.id}", token: @token)
    assert_response :success
    assert_not Field.exists?(qty.id)
    api(:delete, "/api/v1/fields/#{@jobs.name.id}", token: @token)
    assert_response :unprocessable_entity
  end

  test "lookup and rollup fields accept link and target fields by name or key" do
    shop = create_shop
    credit = add_field(shop.customers, "Credit", "number")
    link_key = shop.key("Customer")
    phone_key = shop.key("Phone")

    lookup = api(:post, "/api/v1/tables/#{shop.jobs.id}/fields", token: @token,
      params: { name: "Client phone", type: "lookup", options: { link: "customer", field: "phone" } })
    assert_response :created
    assert_equal({ "link" => link_key, "field" => phone_key }, lookup.dig("data", "options").slice("link", "field"))

    rollup = api(:post, "/api/v1/tables/#{shop.jobs.id}/fields", token: @token,
      params: { name: "Total credit", type: "rollup", options: { link: "Customer", field: "Credit", function: "sum" } })
    assert_response :created
    assert_equal({ "link" => link_key, "field" => credit.key, "function" => "sum" }, rollup.dig("data", "options").slice("link", "field", "function"))
  end

  test "rows: listed with filters, sorts, a view and paging, each list saying its total" do
    api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Gate", "Price" => 80, "Status" => "Open" } })
    listed = api(:get, "#{@table}/rows", token: @token, params: { sort: "-Price" })
    assert_equal %w[Roof Fence Gate], listed["data"].map { it["title"] }
    assert_equal [ 3, 0, 100 ], listed.values_at("total", "offset", "limit")
    assert_equal({ "key" => @jobs.price.key, "name" => "Price", "type" => "currency" }, listed["fields"][1])

    filtered = api(:get, "#{@table}/rows", token: @token,
      params: { filter: [ { field: "Status", op: "is", value: "Open" } ].to_json, sort: [ { field: @jobs.price.key } ].to_json })
    assert_equal %w[Gate Roof], filtered["data"].map { it["title"] }
    assert_equal 2, filtered["total"]

    paged = api(:get, "#{@table}/rows", token: @token, params: { sort: "Price", offset: 1, limit: 1 })
    assert_equal [ [ "Fence" ], 3 ], [ paged["data"].map { it["title"] }, paged["total"] ]

    view = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Open jobs", "filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]).view
    by_view = api(:get, "#{@table}/rows", token: @token, params: { view: view.id, sort: "-Price" })
    assert_equal %w[Roof Gate], by_view["data"].map { it["title"] }

    refused = api(:get, "#{@table}/rows", token: @token, params: { filter: [ { field: "Price", op: "; DROP TABLE pages" } ].to_json })
    assert_response :unprocessable_entity
    assert_match "Price cannot be filtered with", refused.dig("error", "message")
    api(:get, "#{@table}/rows", token: @token, params: { limit: 501 })
    assert_response :unprocessable_entity
  end

  test "board and calendar views (M7) are listed like any view, and rows read through them" do
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-10" })
    edit = Views::Edit.new(members(:owner), @jobs.table)
    board = edit.create("layout" => "board", "group_by" => { "field" => @jobs.status.key, "direction" => "asc" }).view
    calendar = edit.create("layout" => "calendar", "date_field" => due.key, "filters" => [ { "field" => due.key, "op" => "is_not_empty" } ]).view
    views = api(:get, @table, token: @token).dig("data", "views")
    assert_equal %w[grid board calendar], views.map { it["layout"] }
    assert_equal due.key, views.last["date_field"]

    by_board = api(:get, "#{@table}/rows", token: @token, params: { view: board.id })
    assert_response :success
    assert_equal %w[Roof Fence], by_board["data"].map { it["title"] }, "grouped by Status: Open first"
    by_calendar = api(:get, "#{@table}/rows", token: @token, params: { view: calendar.id })
    assert_equal [ [ "Roof" ], 1 ], [ by_calendar["data"].map { it["title"] }, by_calendar["total"] ], "the calendar view's filter"
  end

  test "rows: one or many added, read, changed by the fields sent, trashed; logged as the agent, marked with its owner" do
    one = api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Deck", @jobs.price.key => "12.50", "status" => "Done" } })
    assert_response :created
    deck = Page.find(one.dig("data", "id"))
    assert_equal({ @jobs.name.key => "Deck", @jobs.price.key => 12.5, @jobs.status.key => @jobs.done }, one.dig("data", "values"))
    assert_equal deck.table.id, one.dig("data", "table_id")

    many = api(:post, "#{@table}/rows", token: @token, params: { rows: [ { values: { "Name" => "Shed" } }, { values: { "Name" => "Porch", "Price" => 5 } } ] })
    assert_response :created
    assert_equal %w[Shed Porch], many["data"].map { it["title"] }

    refused = api(:post, "#{@table}/rows", token: @token, params: { rows: [ { values: { "Name" => "Ok" } }, { values: { "Price" => "lots" } } ] })
    assert_response :unprocessable_entity
    assert_equal [ { "message" => "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.", "field" => @jobs.price.key, "index" => 1 } ], refused.dig("error", "problems")
    assert_not Page.rows.exists?(title: "Ok"), "a refused value refuses every row"
    api(:post, "#{@table}/rows", token: @token, params: { rows: Array.new(101) { { values: {} } } })
    assert_response :unprocessable_entity

    changed = api(:patch, "/api/v1/rows/#{deck.id}", token: @token, params: { values: { "Price" => 20 } })
    assert_response :success
    assert_equal [ "Deck", 20 ], changed.dig("data", "values").values_at(@jobs.name.key, @jobs.price.key)
    read = api(:get, "/api/v1/rows/#{deck.id}", token: @token)
    assert_equal 20, read.dig("data", "values", @jobs.price.key)

    sign_in_as members(:owner)
    get page_activity_path(deck)
    assert_match "Sync bot (agent of Eddie Editor) changed Price from $12.50 to $20.00", response.body

    api(:delete, "/api/v1/rows/#{deck.id}", token: @token)
    assert deck.reload.trashed?
    api(:get, "/api/v1/rows/#{deck.id}", token: @token)
    assert_response :not_found
  end

  test "a change made since the version read, or to a value since it was read, answers 409" do
    read = api(:get, "/api/v1/rows/#{@jobs.roof.id}", token: @token)
    version = read.dig("data", "version")
    assert_equal %("#{version}"), response.headers["ETag"]

    Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.price.key => "999" })
    stale = api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Price" => 1 } }, headers: { "If-Match" => %("#{version}") })
    assert_response :conflict
    assert_equal 409, stale.dig("error", "status")
    assert_match "Someone else changed this row", stale.dig("error", "message")
    assert_equal 999, @jobs.roof.reload.values[@jobs.price.key]

    clash = api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token,
      params: { values: { "Price" => 5, "Status" => "Done" }, expected: { "Price" => 1200, "Status" => @jobs.open } })
    assert_response :conflict
    assert_equal "Someone else changed Price while you were editing. Reload to see their change.", clash.dig("error", "message")
    assert_equal [ 999, @jobs.open ], @jobs.roof.reload.values.values_at(@jobs.price.key, @jobs.status.key), "nothing of a conflicted change is written"

    api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Price" => 1 } }, headers: { "If-Match" => "yesterday" })
    assert_response :unprocessable_entity, "a version of the wrong shape is refused, not a conflict"

    fresh = api(:get, "/api/v1/rows/#{@jobs.roof.id}", token: @token).dig("data", "version")
    api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Price" => 1 } }, headers: { "If-Match" => fresh })
    assert_response :success
  end

  test "a repeated POST with the same Idempotency-Key adds one row and answers the first answer again" do
    headers = { "Idempotency-Key" => "deck-1" }
    first = api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Deck" } }, headers: headers)
    assert_response :created
    again = api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Deck" } }, headers: headers)
    assert_response :created
    assert_equal first, again
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal 1, @jobs.table.live_rows.where(title: "Deck").count

    api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Other" } }, headers: headers)
    assert_response :unprocessable_entity, "the same key for another request is refused"

    _, other = create_agent(members(:owner), name: "Other bot")
    api(:post, "#{@table}/rows", token: other, params: { values: { "Name" => "Deck" } }, headers: headers)
    assert_response :created, "keys belong to their agent"

    travel 25.hours do
      api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Deck" } }, headers: headers)
      assert_response :created
      assert_nil response.headers["Idempotent-Replayed"], "a key lasts 24 hours"
    end
  end

  test "Idempotency-Key answers go after a day, and with their agent when it is deactivated" do
    api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "Deck" } }, headers: { "Idempotency-Key" => "a" })
    _, other = create_agent(members(:owner), name: "Other bot")
    api(:post, "#{@table}/rows", token: other, params: { values: { "Name" => "Shed" } }, headers: { "Idempotency-Key" => "b" })
    assert_equal 2, IdempotencyKey.count
    assert_equal [ { "ids" => [ @jobs.table.live_rows.find_by(title: "Deck").id ], "many" => false } ], IdempotencyKey.where(member: @agent).map(&:resource_ids), "what was made, never its values"

    @agent.deactivate
    assert_equal 1, IdempotencyKey.count
    travel 25.hours do
      RemoveOldIdempotencyKeysJob.perform_now
      assert_equal 0, IdempotencyKey.count
    end
  end

  test "comments: listed oldest first and added in plain text" do
    added = api(:post, "/api/v1/pages/#{@jobs.roof.id}/comments", token: @token, params: { text: "Booked for Monday.\nBring the ladder." })
    assert_response :created
    assert_equal({ "id" => @agent.id, "name" => "Sync bot", "kind" => "agent", "owner" => { "id" => members(:editor).id, "name" => "Eddie Editor" } }, added.dig("data", "author"))
    comment = Comment.find(added.dig("data", "id"))
    assert_equal "<p>Booked for Monday.</p><p>Bring the ladder.</p>", comment.body.body.to_html.gsub(/\s*\n\s*/, "")
    listed = api(:get, "/api/v1/pages/#{@jobs.roof.id}/comments", token: @token)
    assert_equal [ 1, [ comment.id ] ], [ listed["total"], listed["data"].map { it["id"] } ]

    refused = api(:post, "/api/v1/pages/#{@jobs.roof.id}/comments", token: @token, params: { text: "  " })
    assert_response :unprocessable_entity
    assert_equal "Write something before posting.", refused.dig("error", "message")

    sign_in_as members(:owner)
    get page_activity_path(@jobs.roof)
    assert_match "Sync bot (agent of Eddie Editor)", response.body, "the comment is marked as the agent's"
  end

  test "a viewer agent reads but every write is 404, as on the web" do
    _, token = create_agent(members(:editor), role: "viewer", name: "Reader")
    api(:get, "#{@table}/rows", token: token)
    assert_response :success
    api(:post, "#{@table}/rows", token: token, params: { values: { "Name" => "No" } })
    assert_response :not_found
    api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: token, params: { values: { "Name" => "No" } })
    assert_response :not_found
    api(:post, "/api/v1/pages/#{@jobs.roof.id}/comments", token: token, params: { text: "A viewer may comment" })
    assert_response :created
  end

  test "search (M13) finds what the agent may see, pages then rows, paged in the list shape" do
    Page.add(created_by: members(:owner), title: "Roof checklist")
    private_page = Page.add(created_by: members(:owner), title: "Roof secrets")
    Sharing.new(members(:owner), private_page).restrict
    body = api(:get, "/api/v1/search", token: @token, params: { q: "roof" })
    assert_response :success
    assert_equal [ [ "page", "Roof checklist" ], [ "row", "Roof" ] ], body["data"].map { it.values_at("kind", "title") }
    assert_equal [ 2, 0, 50 ], body.values_at("total", "offset", "limit"), "the restricted page is neither listed nor counted"
    assert_equal({ "id" => @jobs.table.id, "title" => "Jobs" }, body["data"].second["table"])

    second = api(:get, "/api/v1/search", token: @token, params: { q: "roof", offset: 1, limit: 1 })
    assert_equal [ "Roof" ], second["data"].map { it["title"] }
    rows = api(:get, "/api/v1/search", token: @token, params: { q: "roof", group: "rows" })
    assert_equal [ [ "Roof" ], 1 ], [ rows["data"].map { it["title"] }, rows["total"] ]

    api(:get, "/api/v1/search", token: @token, params: { q: "roof", group: "tables" })
    assert_response :unprocessable_entity
    api(:get, "/api/v1/search", token: @token, params: { q: "roof", limit: 51 })
    assert_response :unprocessable_entity
  end

  test "a body is read only with a working token, and only up to its limit" do
    parsed = 0
    parse = JSON.method(:parse)
    JSON.define_singleton_method(:parse) { |*args, **options| parsed += 1 if args.first.to_s.include?("Deck"); parse.call(*args, **options) }
    post "#{@table}/rows", params: %({"values":{"Name":"Deck"}}), headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
    post "#{@table}/rows", params: "{Deck", headers: { "Content-Type" => "application/json", "Authorization" => "Bearer no" }
    assert_response :unauthorized
    assert_equal 0, parsed
    JSON.define_singleton_method(:parse, parse)

    api(:post, "#{@table}/rows", token: @token, params: { values: { "Name" => "x" * Api::V1::BaseController::MAXIMUM_BODY } })
    assert_response :content_too_large
    assert_equal "The body is larger than 20 MB.", response.parsed_body.dig("error", "message")

    post "#{@table}/rows", params: %({"values":{"Name":"\xFF"}}).b, headers: { "Content-Type" => "application/json", "Authorization" => "Bearer #{@token}" }
    assert_response :bad_request
    post "#{@table}/rows", params: "not json", headers: { "Authorization" => "Bearer #{@token}" } # as a form
    assert_response :bad_request
    assert_equal "The body is not valid JSON.", response.parsed_body.dig("error", "message")
    post "#{@table}/rows", params: %({"values":{"Name":"Sent as a form"}}), headers: { "Authorization" => "Bearer #{@token}", "Content-Type" => "application/x-www-form-urlencoded" }
    assert_response :created
  ensure
    JSON.define_singleton_method(:parse, parse)
  end

  test "a repeat is the same request however its JSON is laid out" do
    headers = { "Idempotency-Key" => "laid-out", "Content-Type" => "application/json", "Authorization" => "Bearer #{@token}" }
    send_it = ->(text) { post "#{@table}/rows", params: text, headers: headers }
    send_it.(%({"values":{"Name":"Deck","Price":"12"}}))
    assert_response :created
    send_it.(%({ "values": {\n "Price": "12", "Name": "Deck" } }))
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    send_it.(%({"values":{"Name":"Deck","Price":"13"}}))
    assert_response :unprocessable_entity
    assert_equal 1, @jobs.table.live_rows.where(title: "Deck").count
  end
end

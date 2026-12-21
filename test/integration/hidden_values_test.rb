require "test_helper"

# Every page and JSON answer a member can reach for a row whose values come
# partly from a table they may not view: none of those values, titles or the
# table's name is anywhere in what is sent. Customers is restricted to the
# owner; the editor may change Jobs.
class HiddenValuesTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  include ActiveJob::TestHelper

  HIDDEN = [ "555 0100", "Acme Builders", "Customers" ].freeze

  setup do
    @shop = create_shop
    @lead = add_field(@shop.jobs, "Lead", "formula", { "formula" => %(CONCAT({Customer phone}, " / ", {Customer})) })
    @view = @shop.jobs.default_view
    assert Views::Edit.new(members(:owner), @shop.jobs).update(@view, { "filters" => [ { "field" => @lead.key, "op" => "contains", "value" => "555 0100" } ] }).ok?
    Sharing.new(members(:owner), @shop.customers).restrict
    sign_in_as members(:editor)
  end

  test "no page or answer a member reaches carries a value from a table they may not view" do
    deck = @shop.deck
    reached = {
      "the row page" => -> { get page_path(deck) },
      "the side panel" => -> { get page_path(deck), headers: { "Turbo-Frame" => "row_panel" } },
      "the table page" => -> { get page_path(@shop.jobs) },
      "the view page" => -> { get page_view_path(@shop.jobs, @view) },
      "the view's JSON" => -> { get page_view_path(@shop.jobs, @view, format: :json) },
      "the rows' JSON" => -> { get page_rows_path(@shop.jobs, format: :json) },
      "Find's matches" => -> { get matches_page_rows_path(@shop.jobs, format: :json), params: { q: "acme" } },
      "the row's activity" => -> { get page_activity_path(deck) },
      "a field's controls" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer phone"]) },
      "a field's JSON" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer"], format: :json) },
      "the link field's controls" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer"]) },
      "what a new field can read" => -> { get new_page_field_path(@shop.jobs, format: :json) },
      "the formula editor" => -> { get page_formula_path(@shop.jobs, format: :json), params: { text: "{Lead}", catalog: 1 } },
      "a cell's write" => -> { patch page_values_path(deck, format: :json), params: { values: { @shop.key("Qty") => "5" } }, as: :json },
      "a paste" => -> { patch page_cells_path(@shop.jobs, format: :json), params: { rows: [ { id: deck.id, values: { @shop.key("Qty") => "6" } } ] }, as: :json },
      "clearing" => -> { post page_clear_path(@shop.jobs, format: :json), params: { view: @shop.jobs.views.create!(name: "Plain").id, row_ids: first_two_rows, fields: [ @shop.key("Customer"), @lead.key ] }, as: :json },
      # M13: search and export.
      "a search for a hidden value" => -> { get search_path(q: "acme") },
      "the header's search" => -> { get search_path(q: "0100", frame: 1) },
      "a search for the hidden table" => -> { get search_path(q: "customer") },
      "a search that finds the row" => -> { get search_path(q: "Deck") },
      "the view as CSV" => -> { get page_view_export_path(@shop.jobs, @shop.jobs.default_view) },
      "the filtered view as CSV" => -> { get page_view_export_path(@shop.jobs, @view) }
    }
    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      reached.each do |what, request|
        request.call
        assert_includes [ 200, 202, 422 ], response.status, what
        HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
      end
    end
    HIDDEN.each { |hidden| assert_not_includes broadcasts.to_json, hidden, "a live signal sends #{hidden}" }

    get page_path(deck)
    assert_select "[data-controller=link-picker]", 0, "no search of a table the member may not view (M14)"
    expected = JSON.parse(Nokogiri::HTML(response.body).at("input[name=expected]")["value"])
    assert_equal [ @shop.key("Job name"), @shop.key("Price"), @shop.key("Qty") ].sort, expected.keys.sort, "the form names only values the member may write"
    assert_equal [ @shop.acme.id ], @shop.value(deck, "Customer"), "clearing left the hidden link alone"
  end

  test "forms, embedded views and public pages (M8) carry no value from a table the reader may not view" do
    form = Views::Edit.new(members(:owner), @shop.jobs).create("layout" => "form", "name" => "Job requests").view
    token = Views::Edit.new(members(:owner), @shop.jobs).switch_on_form_link(form)
    page = Page.add(created_by: members(:owner), title: "Our work")
    plain = @shop.jobs.views.create!(name: "Every job")
    # The filtered view shows its placeholder through a public link (it filters by Lead); the plain one its rows.
    embed = [ @view, plain ].map { %(<action-text-attachment sgid="#{it.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>) }.join
    assert Page.find(page.id).then { |found| patch(page_body_path(found), params: { page: { body: embed, body_version: found.body_version } }, as: :json) && response.successful? }
    link = Sharing.new(members(:owner), @shop.jobs).create_link
    # Jobs under the page, so the page's public link reaches its embedded grid.
    Page.find(@shop.jobs.id).move_to(parent: Page.find(page.id), sharing_confirmed: true, by: members(:owner))
    linked_page = Sharing.new(members(:owner), page).create_link

    reached = {
      "a page with the grid embedded" => -> { get page_path(page) },
      "the member's form" => -> { get page_view_path(@shop.jobs, form) },
      "the public form" => -> { get public_form_path(token: token) },
      "the public table page" => -> { get public_link_page_path(token: link.token) },
      "a public row page" => -> { get public_page_path(@shop.deck, token: link.token) },
      "a public page with the grid embedded" => -> { get public_link_page_path(token: linked_page.token) }
    }
    reached.each do |what, request|
      request.call
      assert_response :success, what
      HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
    end

    get public_link_page_path(token: linked_page.token)
    assert_includes response.body, "Deck", "the public page draws the embedded rows"
    get page_view_path(@shop.jobs, form)
    assert_includes response.body, "Links to rows you cannot see.", "the member's form offers no rows of the hidden table"
    get public_form_path(token: token)
    assert_not_includes response.body, "values[#{@shop.key("Customer")}]", "a public form never offers a link"
    assert_not_includes response.body, "values[#{@shop.key("Amount")}]", "nor a computed field"

    post page_view_submission_path(@shop.jobs, form), params: { values: { @shop.key("Job name") => "Shed", @shop.key("Customer") => [ "Acme Builders" ] } }
    assert_not Page.rows.exists?(parent: @shop.jobs, title: "Shed"), "a form cannot link rows the member cannot see"
  end

  test "a view's public link (#103) made by a member who may not view a table carries none of its values, and cannot use one" do
    stage = add_field(@shop.jobs, "Stage", "single_select", { choices: %w[Open Done] })
    due = add_field(@shop.jobs, "Due", "date")
    assert Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { stage.key => stage.value_type.choices.first["id"], due.key => "2026-11-10" }).ok?
    owner = Views::Edit.new(members(:owner), @shop.jobs)
    shown = [ @shop.key("Customer"), @shop.key("Customer phone"), @lead.key ]
    views = {
      grid: owner.create("name" => "Every job").view,
      board: owner.create("layout" => "board", "group_by" => { "field" => stage.key, "direction" => "asc" }, "card_fields" => shown).view,
      calendar: owner.create("layout" => "calendar", "date_field" => due.key, "card_fields" => shown).view
    }
    tokens = views.transform_values do |view|
      post page_view_public_link_path(@shop.jobs, view)
      Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
    end
    post page_view_public_link_path(@shop.jobs, @view)
    assert_equal "It uses Lead, which shows data you do not have access to.", flash[:alert], "a view filtered by a hidden value cannot be shared by the editor"
    sign_out

    reached = views.flat_map do |name, view|
      [ [ "the #{name}", public_view_path(view, token: tokens[name], month: "2026-11") ],
        [ "a row of the #{name}", public_view_row_path(view, @shop.deck, token: tokens[name]) ] ]
    end
    reached.each do |what, url|
      get url
      assert_response :success, what
      HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
      assert_includes response.body, "Deck", what
    end
    get public_view_path(views[:grid], token: tokens[:grid])
    assert_equal [ "Name", "Price", "Qty", "Amount", "Stage", "Due" ], css_select("table.rows-table thead th").map { it.text.strip },
      "a link, lookup or formula from the hidden table is left out, not counted"
  end

  test "boards and calendars (M7) carry no value from a table the reader may not view, and say the rule in place of rows" do
    owner = Views::Edit.new(members(:owner), @shop.jobs)
    stage = add_field(@shop.jobs, "Stage", "single_select", { choices: %w[Open Done] })
    due = add_field(@shop.jobs, "Due", "date")
    booked = add_field(@shop.jobs, "Booked", "formula", { "formula" => %(IF({Customer phone} = "", DATEADD({Due}, 1, "days"), DATEADD({Due}, 2, "days"))) })
    assert Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { stage.key => "Open", due.key => "2026-11-10" }).ok?
    shown = [ @shop.key("Customer"), @shop.key("Customer phone"), @lead.key ]
    board = owner.create("layout" => "board", "group_by" => { "field" => stage.key, "direction" => "asc" }, "card_fields" => shown).view
    calendar = owner.create("layout" => "calendar", "date_field" => due.key, "card_fields" => shown).view
    by_booked = owner.create("layout" => "calendar", "date_field" => booked.key).view
    filtered = owner.create("layout" => "board", "group_by" => { "field" => stage.key, "direction" => "asc" }, "filters" => @view.filters).view
    open = stage.value_type.choices.first["id"]

    reached = {
      "the board's page" => -> { get page_view_path(@shop.jobs, board) },
      "the board's JSON" => -> { get page_view_board_path(@shop.jobs, board, format: :json) },
      "a board column's next cards" => -> { get page_view_board_path(@shop.jobs, board, format: :json), params: { column: open, offset: "0" } },
      "a board filtered by a hidden field" => -> { get page_view_board_path(@shop.jobs, filtered, format: :json) },
      "the calendar's page" => -> { get page_view_path(@shop.jobs, calendar) },
      "the calendar's month (and a day's list)" => -> { get page_view_calendar_path(@shop.jobs, calendar, format: :json), params: { from: "2026-11-01", to: "2026-12-01" } },
      "the calendar's rows with no date" => -> { get page_view_calendar_path(@shop.jobs, calendar, format: :json), params: { undated: "1" } },
      "a calendar dated by a hidden formula" => -> { get page_view_calendar_path(@shop.jobs, by_booked, format: :json), params: { from: "2026-11-01", to: "2026-12-01" } },
      "its rows with no date" => -> { get page_view_calendar_path(@shop.jobs, by_booked, format: :json), params: { undated: "1" } },
      "a card dragged to a column and a place" => -> { patch page_values_path(@shop.deck), params: { values: { stage.key => "Done" }, expected: { stage.key => open }, before_id: @shop.fence.id.to_s }, as: :json },
      "an entry dragged to a day" => -> { patch page_values_path(@shop.deck), params: { values: { due.key => "2026-11-12" } }, as: :json }
    }
    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      reached.each do |what, request|
        request.call
        assert_includes [ 200, 422 ], response.status, what
        HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
      end
    end
    HIDDEN.each { |hidden| assert_not_includes broadcasts.to_json, hidden, "a live signal sends #{hidden}" }

    get page_view_board_path(@shop.jobs, board, format: :json)
    card = response.parsed_body["columns"].flat_map { it["rows"] }.find { it["id"] == @shop.deck.id }
    assert_equal [ { "hidden" => 1 } ] * 3, card["values"].values_at(*shown), "a card shows the hidden marker"
    get page_view_calendar_path(@shop.jobs, calendar, format: :json), params: { from: "2026-11-01", to: "2026-12-01" }
    entry = response.parsed_body["rows"].find { it["id"] == @shop.deck.id }
    assert_equal({ "hidden" => 1 }, entry["values"][@lead.key], "an entry shows the hidden marker")
    [ -> { get page_view_board_path(@shop.jobs, filtered, format: :json) },
      -> { get page_view_calendar_path(@shop.jobs, by_booked, format: :json), params: { from: "2026-11-01", to: "2026-12-01" } } ].each do |request|
      request.call
      assert_response :unprocessable_entity
      assert_match(/\AYou cannot .+: it shows data you do not have access to\.\z/, response.parsed_body["errors"].sole, response.parsed_body["errors"].inspect)
      assert_nil response.parsed_body["columns"] || response.parsed_body["total"], "no counts in place of the rule"
    end
  end

  test "Find never matches a value from a table the member may not view (#101)" do
    [ "acme", "0100", "customers" ].each do |term|
      get matches_page_rows_path(@shop.jobs, format: :json), params: { view: @shop.jobs.views.create!(name: "Plain #{term}").id, q: term }
      assert_equal 0, response.parsed_body["total"], term
    end
  end

  test "clearing refuses a link to rows the member cannot see, and a computed field, by name" do
    view = @shop.jobs.views.create!(name: "Plain")
    post page_clear_path(@shop.jobs, format: :json), params: { view: view.id, row_ids: first_two_rows, fields: [ @shop.key("Customer"), @lead.key, @shop.key("Qty") ] }, as: :json
    assert_response :success
    assert_equal [ "Customer links to rows you cannot see.", "Lead is worked out by datum and cannot be changed." ], response.parsed_body["refused"].map { it["message"] }
    assert_equal 2, response.parsed_body["cleared"]
    assert_equal [ @shop.acme.id ], @shop.value(@shop.deck, "Customer")
    assert_nil @shop.value(@shop.deck, "Qty")
  end

  test "a hidden table's name reaches the member nowhere: not by a link to its id, nor once it is deleted" do
    missing = Page.maximum(:id) + 1_000
    [ @shop.customers.id, missing ].each do |id|
      post page_fields_path(@shop.jobs, format: :json), params: { field: { name: "Peek", type: "link", options: { table: id } } }, as: :json
      assert_response :unprocessable_entity
      assert_equal [ "Peek needs a table you can change to link to." ], response.parsed_body["errors"]
    end

    customers = Page.find(@shop.customers.id)
    customers.trash(by: members(:owner))
    customers.reload.destroy_for_good(by: members(:owner))
    get page_rows_path(@shop.jobs, format: :json)
    assert_not_includes response.body, "Customers"
    assert_includes response.body, "The table Customer linked to was deleted."
  end

  test "the API, MCP and webhooks (M11) carry no value from a table the agent may not view" do
    _, token = create_agent(members(:editor))
    deck = @shop.deck
    jobs = @shop.jobs
    mcp = ->(name, arguments) { api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }) }
    reached = {
      "the tree" => -> { api(:get, "/api/v1/pages", token: token, params: { limit: 500 }) },
      "the table" => -> { api(:get, "/api/v1/tables/#{jobs.id}", token: token) },
      "the rows" => -> { api(:get, "/api/v1/tables/#{jobs.id}/rows", token: token) },
      "the rows through the filtered view" => -> { api(:get, "/api/v1/tables/#{jobs.id}/rows", token: token, params: { view: @view.id }) },
      "a filter on the hidden field" => -> { api(:get, "/api/v1/tables/#{jobs.id}/rows", token: token, params: { filter: [ { field: "Lead", op: "contains", value: "555" } ].to_json }) },
      "the row" => -> { api(:get, "/api/v1/rows/#{deck.id}", token: token) },
      "the row's page" => -> { api(:get, "/api/v1/pages/#{deck.id}", token: token) },
      "a change" => -> { api(:patch, "/api/v1/rows/#{deck.id}", token: token, params: { values: { "Qty" => 5 } }) },
      "a new row" => -> { api(:post, "/api/v1/tables/#{jobs.id}/rows", token: token, params: { values: { "Job name" => "Shed" } }) },
      "linking a hidden row" => -> { api(:post, "/api/v1/tables/#{jobs.id}/rows", token: token, params: { values: { "Customer" => [ @shop.acme.id ] } }) },
      "a new field reading the hidden one" => -> { api(:post, "/api/v1/tables/#{jobs.id}/fields", token: token, params: { name: "Peek", type: "formula", options: { formula: "{Customer phone}" } }) },
      "MCP read_table" => -> { mcp.call("read_table", { "id" => jobs.id }) },
      "MCP list_rows" => -> { mcp.call("list_rows", { "table_id" => jobs.id }) },
      "MCP read_row" => -> { mcp.call("read_row", { "id" => deck.id }) },
      "MCP list_pages" => -> { mcp.call("list_pages", {}) },
      "MCP update_row" => -> { mcp.call("update_row", { "id" => deck.id, "values" => { "Qty" => 6 } }) },
      # M13: search through the API and MCP.
      "a search for a hidden value" => -> { api(:get, "/api/v1/search", token: token, params: { q: "acme" }) },
      "a search for the hidden phone" => -> { api(:get, "/api/v1/search", token: token, params: { q: "0100", group: "rows" }) },
      "a search for the hidden table" => -> { api(:get, "/api/v1/search", token: token, params: { q: "customer" }) },
      "a search that finds the row" => -> { api(:get, "/api/v1/search", token: token, params: { q: "deck" }) },
      "MCP search" => -> { mcp.call("search", { "q" => "acme" }) },
      "MCP search for the row" => -> { mcp.call("search", { "q" => "deck" }) }
    }
    reached.each do |what, request|
      request.call
      assert_includes [ 200, 201, 422 ], response.status, what
      HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
    end
    assert_equal [ @shop.acme.id ], @shop.value(deck, "Customer")
    lookup = api(:get, "/api/v1/tables/#{jobs.id}", token: token)["data"]["fields"].find { it["key"] == @shop.key("Customer phone") }
    assert_equal [ [], false ], lookup.values_at("operators", "sortable"), "a hidden field offers no operators the query would refuse"
    row = api(:get, "/api/v1/rows/#{deck.id}", token: token)
    assert_equal({ "hidden" => 1 }, row.dig("data", "values", @shop.key("Customer")), "a hidden link is only a count")

    listener = WebhookListener.new
    create_webhook(listener.url, owner: members(:editor))
    write_values(@shop, deck, { "Qty" => "7", "Customer" => [ @shop.birch.id ] })
    payload = Delivery.last.payload.to_json
    HIDDEN.each { |hidden| assert_not_includes payload, hidden, "a webhook of the editor's sends #{hidden}" }
    assert_not_includes payload, "Birch Homes"
  ensure
    listener&.close
  end

  test "an Idempotency-Key repeat (M11) reads what it made again, as the agent is now: no value it may no longer see" do
    agent, token = create_agent(members(:editor))
    Sharing.new(members(:owner), @shop.customers).add(agent, "view")
    headers = { "Idempotency-Key" => "job-1" }
    params = { values: { @shop.key("Job name") => "Shed", "Price" => 10, "Qty" => 2, "Customer" => [ @shop.acme.id ] } }
    first = api(:post, "/api/v1/tables/#{@shop.jobs.id}/rows", token: token, params: params, headers: headers)
    assert_response :created
    assert_includes first.to_json, "555 0100", "shared, the agent sees the customer's phone"

    Sharing.new(members(:owner), @shop.customers).remove(agent)
    again = api(:post, "/api/v1/tables/#{@shop.jobs.id}/rows", token: token, params: params, headers: headers)
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first.dig("data", "id"), again.dig("data", "id")
    HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "the replay sends #{hidden}" }
    assert_equal({ "hidden" => 1 }, again.dig("data", "values", @shop.key("Customer")))
    assert_equal 1, @shop.jobs.live_rows.where(title: "Shed").count
    assert_not IdempotencyKey.where(member: agent).where("resource_ids LIKE '%555%'").exists?, "no value is kept with the key"

    Sharing.new(members(:owner), @shop.jobs).restrict
    api(:post, "/api/v1/tables/#{@shop.jobs.id}/rows", token: token, params: params, headers: headers)
    assert_response :not_found, "a replay of a row the agent may no longer see is 404"
  end

  test "rules (M12): no screen, run or notification carries a hidden value, and a rule cannot be built from one" do
    # The owner's rule watches Lead (it reads Customers) and puts hidden values in its message.
    rule = create_rule(@shop.jobs, name: "Lead found", trigger: "changed", watch_field: @lead.key, op: "contains", value: "555 0100",
      action: "notify", notify: "member:#{members(:editor).id}", message: "{Name}: {Lead} {Customer phone} {Customer}")
    # Two with no name: each is named, wherever it is shown, by its sentence built for the reader.
    note = add_field(@shop.jobs, "Note", "text")
    unnamed = [ { action: "set_field", set_field: note.key, set_value: "vip" }, { action: "notify", notify: "member:#{members(:editor).id}", message: "" } ].map do
      create_rule(@shop.jobs, trigger: "changed", watch_field: @lead.key, op: "contains", value: "555 0100", **it)
    end
    assert_equal [ "", "" ], unnamed.map { it.reload.name }, "no name is stored for a rule saved without one"
    resolving("hooks.example.test" => [ "93.184.216.34" ]) do
      post page_rules_path(@shop.jobs), params: { rule: { trigger: "created", action: "webhook", url: "http://hooks.example.test/x" } }
      assert_response :redirect, "the editor's webhook rule"
      post page_rules_path(@shop.jobs, format: :html), params: { rule: { name: "Watch me", trigger: "changed", watch_field: @lead.key, op: "is_not_empty",
        action: "set_field", set_field: @shop.key("Qty"), set_value: "1" } }
      assert_response :unprocessable_entity
      assert_includes response.body, "You cannot use Lead in a rule: it shows data you do not have access to."
      post page_rules_path(@shop.jobs), params: { rule: { trigger: "created", action: "notify", notify: "member:#{members(:editor).id}", message: "{Customer phone}" } }
      assert_response :unprocessable_entity
      assert_includes response.body, "You cannot use Customer phone in a rule: it shows data you do not have access to."

      shed = Rows::Write.new(members(:owner)).create(@shop.jobs, @shop.key("Job name") => "Shed", @shop.key("Customer") => [ @shop.acme.id ]).row
      perform_enqueued_jobs(only: RunRulesJob)
      perform_enqueued_jobs(only: RunRulesJob)
      assert_equal "ran", RuleRun.where(rule_id: rule.id, row_id: shed.id).sole.state
      @shed = shed
    end
    webhook_rule = Rule.find_by!(action: "webhook")

    reached = {
      "the rules" => -> { get page_rules_path(@shop.jobs) },
      "the rule" => -> { get page_rule_path(@shop.jobs, rule) },
      "the webhook rule" => -> { get page_rule_path(@shop.jobs, webhook_rule) },
      "an unnamed rule and its runs" => -> { get page_rule_path(@shop.jobs, unnamed.first) },
      "the other unnamed rule" => -> { get page_rule_path(@shop.jobs, unnamed.last) },
      "the row's activity, naming the rule that changed it" => -> { get page_activity_path(@shed) },
      "the notifications" => -> { get notifications_path },
      "run now" => -> { post page_rule_runs_path(@shop.jobs, rule), params: { row: "Deck" } },
      "the rule after run now" => -> { get page_rule_path(@shop.jobs, rule) }
    }
    reached.each do |what, request|
      request.call
      assert_includes [ 200, 302 ], response.status, what
      HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
    end
    note = Notification.where(member: members(:editor), kind: "rule").order(:id).last
    assert_equal "Deck: 1 value you cannot see 1 value you cannot see 1 row you cannot see", note.message
    get page_rule_path(@shop.jobs, rule)
    assert_includes response.body, "When Lead comes to contain a value you cannot see, notify Eddie Editor"
    get page_activity_path(@shed)
    assert_includes response.body, "Rule: When Lead comes to contain a value you cannot see, set Note to vip set Note to vip"
    assert_includes Notification.where(member: members(:editor), kind: "rule").pluck(:message),
      "When Lead comes to contain a value you cannot see, notify Eddie Editor: Shed"
    payload = Delivery.where(url: "http://hooks.example.test/x").last.payload.to_json
    HIDDEN.each { |hidden| assert_not_includes payload, hidden, "the editor's webhook rule sends #{hidden}" }
  end

  test "a link to rows the member cannot see is not cleared by sending nothing for it" do
    row = Page.find(@shop.deck.id)
    patch page_values_path(row), params: { values: { @shop.key("Customer") => nil } }, as: :json
    assert_equal [ @shop.acme.id ], @shop.value(@shop.deck, "Customer")
    assert_includes Array(Page.find(@shop.acme.id).values[@shop.key("Jobs")]), @shop.deck.id, "the hidden table's row keeps its side of the link"
  end

  test "a direct write's live signal withholds link, lookup, rollup and foreign formula values and asks subscribers to reread" do
    link_key = @shop.key("Customer")
    lookup_key = @shop.key("Customer phone")
    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      Rows::Write.new(members(:owner)).create(@shop.jobs, { @shop.key("Qty") => 2, link_key => [ @shop.acme.id ] })
    end
    created = broadcasts.find { it["event"] == "created" }
    assert created, "expected a created signal"
    assert_equal true, created["reread"]
    assert_not created["changed"].key?(link_key), "link value must not be broadcast on the table stream"
    assert_not created["changed"].key?(lookup_key), "lookup value must not be broadcast on the table stream"
    assert_not created["changed"].key?(@lead.key), "foreign formula value must not be broadcast on the table stream"
    HIDDEN.each { |hidden| assert_not_includes created.to_json, hidden }
  end

  test "the rule trigger picker hides fields backed by a table the member cannot see" do
    settings = Rules::Settings.new(@shop.jobs, members(:editor), {})
    watchable_keys = settings.watchable.map(&:key)
    assert_includes watchable_keys, @shop.key("Qty")
    assert_not_includes watchable_keys, @shop.key("Customer phone"), "lookup into hidden table must not appear in watchable"
    assert_not_includes watchable_keys, @lead.key, "formula reading hidden table must not appear in watchable"
  end

  private
    # The rows on the first two lines of a plain view, as the grid sends them (#94).
    def first_two_rows
      @shop.jobs.live_rows.order(:position, :id).limit(2).pluck(:id)
    end
end

require "test_helper"

# A view to CSV: its rows in its order with its filters, its visible fields in
# its order, values as text by type, UTF-8 with a BOM, and every value a
# spreadsheet could run as a formula neutralised. Anyone who may view the
# table may export it; anyone else gets 404.
class ViewExportsTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    @jobs = @shop.jobs
    @due = add_field(@jobs, "Due", "date")
    @done = add_field(@jobs, "Done", "checkbox")
    @kind = add_field(@jobs, "Kind", "single_select", { "choices" => %w[Repair New] })
    @note = add_field(@jobs, "Note", "text")
    write_values(@shop, @shop.deck, { "Price" => "12.50" })
    Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { @due.key => "2026-03-04", @done.key => true, @kind.key => "Repair", @note.key => "=HYPERLINK(\"http://evil\")" })
    Rows::Write.new(members(:owner)).update(Page.find(@shop.fence.id), { @note.key => "-2+3", @kind.key => "New" })
    Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Shed", @shop.key("Price") => "-5", @note.key => "@everyone\tthere")
    @view = Views::Edit.new(members(:owner), @jobs).create("name" => "By price").view
    assert Views::Edit.new(members(:owner), @jobs).update(@view, {
      "sorts" => [ { "field" => @shop.key("Price"), "direction" => "desc" } ],
      "filters" => [ { "field" => @shop.key("Price"), "op" => "<", "value" => "200" } ],
      "hidden_fields" => [ @shop.key("Qty"), @shop.key("Customer phone"), @due.key ],
      "field_order" => [ @note.key, @shop.key("Price") ]
    }).ok?
  end

  test "the CSV matches the view exactly, with dangerous leading characters neutralised" do
    sign_in_as members(:viewer)
    get page_view_export_path(@jobs, @view)
    assert_response :success
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_equal "text/csv; charset=utf-8", response.headers["Content-Type"]
    assert_includes response.headers["Content-Disposition"], %(filename="Jobs - By price.csv")
    expected = <<~CSV
      \uFEFFName,Note,Price,Customer,Amount,Done,Kind
      Fence,'-2+3,100.00,Acme Builders,100.00,,New
      Deck,"'=HYPERLINK(""http://evil"")",12.50,Acme Builders,50.00,Yes,Repair
      Shed,'@everyone\tthere,-5.00,,,,
    CSV
    assert_equal expected, response.body.force_encoding("UTF-8")
  end

  test "a value from a table the member may not view is only counted, and a view filtered by one is refused" do
    Sharing.new(members(:owner), @shop.customers).restrict
    sign_in_as members(:editor)
    get page_view_export_path(@jobs, @jobs.default_view)
    assert_response :success
    assert_not_includes response.body, "Acme Builders"
    assert_not_includes response.body, "555 0100"
    assert_includes response.body, "1 row you cannot see"

    assert Views::Edit.new(members(:owner), @jobs).update(@view, { "filters" => [ { "field" => @shop.key("Customer phone"), "op" => "is_not_empty" } ] }).ok?
    get page_view_export_path(@jobs, @view)
    assert_response :unprocessable_entity
    assert_equal "You cannot filter by Customer phone: it shows data you do not have access to.", response.body
  end

  test "a member who may not view the table gets 404, and a view of another table is not found" do
    Sharing.new(members(:owner), @jobs).restrict
    sign_in_as members(:editor)
    get page_view_export_path(@jobs, @view)
    assert_response :not_found
    sign_out
    sign_in_as members(:owner)
    get page_view_export_path(@shop.customers, @view)
    assert_response :not_found
  end

  test "10,000 rows stream out in order, a block at a time" do
    table = Page.add_table(created_by: members(:owner), title: "Big")
    name = table.fields.first
    Rows::Write.new(members(:owner)).create_rows(table, (1..10_000).map { { name.key => format("Row %05d", it) } })
    sign_in_as members(:owner)
    queries = 0
    counter = ->(*, payload) { queries += 1 if payload[:sql].include?(%("pages"."id" IN)) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get page_view_export_path(table, table.default_view) }
    lines = response.body.force_encoding("UTF-8").lines
    assert_equal 10_001, lines.size
    assert_equal "Row 00001\n", lines[1]
    assert_equal "Row 10000\n", lines.last
    assert_operator queries, :>=, 10_000 / Export::View::BLOCK, "rows are read a block at a time"
  end

  test "a board exports by its columns in the field's order, without its hidden columns, with its card fields" do
    jobs = create_jobs_table
    Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Gate", jobs.price.key => "80")
    board = Views::Edit.new(members(:owner), jobs.table).create("layout" => "board", "name" => "By status").view
    assert Views::Edit.new(members(:owner), jobs.table).update(board, { "group_by" => { "field" => jobs.status.key }, "card_fields" => [ jobs.price.key ],
      "sorts" => [ { "field" => jobs.price.key, "direction" => "desc" } ] }).ok?
    sign_in_as members(:viewer)
    get page_view_export_path(jobs.table, board)
    assert_equal "\uFEFFName,Status,Price\nRoof,Open,1200.00\nFence,Done,450.50\nGate,,80.00\n", response.body.force_encoding("UTF-8")

    assert Views::Edit.new(members(:owner), jobs.table).update(board.reload, { "hidden_columns" => [ jobs.done, View::NO_VALUE ] }).ok?
    get page_view_export_path(jobs.table, board)
    assert_equal "\uFEFFName,Status,Price\nRoof,Open,1200.00\n", response.body.force_encoding("UTF-8")
  end

  test "a calendar exports by its date, undated rows last, with its date and entry fields" do
    jobs = create_jobs_table
    due = add_field(jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(Page.find(jobs.roof.id), { due.key => "2026-12-01" })
    Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Gate", due.key => "2026-11-10")
    calendar = Views::Edit.new(members(:owner), jobs.table).create("layout" => "calendar", "date_field" => due.key, "name" => "Due").view
    assert Views::Edit.new(members(:owner), jobs.table).update(calendar, { "card_fields" => [ jobs.status.key ] }).ok?
    sign_in_as members(:viewer)
    get page_view_export_path(jobs.table, calendar)
    assert_equal "\uFEFFName,Due,Status\nGate,2026-11-10,\nRoof,2026-12-01,Open\nFence,,Done\n", response.body.force_encoding("UTF-8")
  end

  test "a board and a calendar export with the member's own filters and sorts, a board's hidden columns still left out" do
    jobs = create_jobs_table
    due = add_field(jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(Page.find(jobs.roof.id), { due.key => "2026-12-01" })
    Rows::Write.new(members(:owner)).update(Page.find(jobs.fence.id), { due.key => "2026-12-01" })
    Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Gate", jobs.price.key => "80", jobs.status.key => "Open")
    board = Views::Edit.new(members(:owner), jobs.table).create("layout" => "board", "name" => "By status").view
    assert Views::Edit.new(members(:owner), jobs.table).update(board, { "group_by" => { "field" => jobs.status.key }, "card_fields" => [ jobs.price.key ],
      "hidden_columns" => [ jobs.done ] }).ok?
    calendar = Views::Edit.new(members(:owner), jobs.table).create("layout" => "calendar", "date_field" => due.key, "name" => "Due").view
    sign_in_as members(:viewer)

    get page_view_export_path(jobs.table, board, filters: [ { field: jobs.price.key, op: ">", value: "100" } ].to_json)
    assert_equal "\uFEFFName,Status,Price\nRoof,Open,1200.00\n", response.body.force_encoding("UTF-8")
    get page_view_export_path(jobs.table, board, sorts: [ { field: jobs.price.key, direction: "asc" } ].to_json)
    assert_equal "\uFEFFName,Status,Price\nGate,Open,80.00\nRoof,Open,1200.00\n", response.body.force_encoding("UTF-8")

    get page_view_export_path(jobs.table, calendar, filters: [ { field: jobs.status.key, op: "is", value: "Done" } ].to_json)
    assert_equal "\uFEFFName,Due,Price,Status\nFence,2026-12-01,450.50,Done\n", response.body.force_encoding("UTF-8")
    get page_view_export_path(jobs.table, calendar, sorts: [ { field: jobs.name.key, direction: "desc" } ].to_json)
    assert_equal "\uFEFFName,Due,Price,Status\nRoof,2026-12-01,1200.00,Open\nFence,2026-12-01,450.50,Done\nGate,,80.00,Open\n", response.body.force_encoding("UTF-8")
    assert_empty board.reload.filters
  end

  test "the table page offers the export to a viewer" do
    sign_in_as members(:viewer)
    get page_view_path(@jobs, @view)
    assert_select "a[href=?]", page_view_export_path(@jobs, @view), text: "Export this view to CSV"
  end
end

require "test_helper"

# Boards and calendars over HTTP: the JSON they read, the endpoints a drag
# writes through (the grid's, so Rows::Write), what a viewer may not do, and
# the workspace's first day of the week.
class BoardCalendarTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @due = add_field(@jobs.table, "Due", "date", { include_time: true })
    @edit = Views::Edit.new(members(:owner), @jobs.table)
    @board = @edit.create("layout" => "board").view
    @calendar = @edit.create("layout" => "calendar").view
  end

  test "an editor adds a board from the view tabs, choosing its field, and the board page draws it" do
    sign_in_as members(:editor)
    get page_path(@jobs.table)
    assert_select "summary", "Add a board"
    assert_select "select[name='view[group_by][field]'] option[value='#{@jobs.status.key}']", "Status"
    post page_views_path(@jobs.table), params: { view: { layout: "board", group_by: { field: @jobs.status.key, direction: "asc" } } }
    view = @jobs.table.views.last
    assert_redirected_to page_view_path(@jobs.table, view)
    follow_redirect!
    assert_select "[data-controller=board][data-board-editable-value=true]"
    assert_select ".view-tabs [aria-current=page]", "Board 4"
  end

  test "the view switcher holds grid, form, board and calendar tabs together, and offers each layout once" do
    form = @edit.create("layout" => "form").view
    sign_in_as members(:editor)
    get page_view_path(@jobs.table, @board)
    assert_equal [ "All rows", "Board 2", "Calendar 3", "Form 4" ], css_select(".view-tabs__tab").map { it.text.strip }
    assert_select ".view-tabs__tab[aria-current=page]", "Board 2"
    assert_select "form[action='#{page_views_path(@jobs.table)}'] button", text: "Add a view", count: 1
    assert_select "form[action='#{page_views_path(@jobs.table)}'] button", text: "Add a form", count: 1
    assert_select "summary", text: "Add a board", count: 1
    assert_select "summary", text: "Add a calendar", count: 1
    assert_select "button", text: /\AAdd a (board|calendar)\z/, count: 0 # no setup-free button for them

    get page_view_path(@jobs.table, form)
    assert_select ".view-tabs__tab[aria-current=page]", "Form 4"
    assert_select "[data-controller=board], [data-controller=calendar]", count: 0
    get page_view_path(@jobs.table, @calendar)
    assert_select "[data-controller=calendar]", count: 1
  end

  test "an embedded board or calendar is a link to open it" do
    page = pages(:handbook)
    sign_in_as members(:editor)
    body = [ @board, @calendar ].map { %(<action-text-attachment sgid="#{it.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>) }.join
    patch page_body_path(page), params: { page: { body: body, body_version: page.body_version } }, as: :json
    assert_response :success
    get page_path(page)
    assert_select ".embed--board a.button[href='#{page_view_path(@jobs.table, @board)}']", "Open Board 2"
    assert_select ".embed--calendar a.button[href='#{page_view_path(@jobs.table, @calendar)}']", "Open Calendar 3"
    assert_select "[data-controller=board], [data-controller=calendar]", count: 0
  end

  test "the board's JSON: columns with counts, the first cards of each, and a column's next page" do
    sign_in_as members(:viewer)
    get page_view_board_path(@jobs.table, @board, format: :json)
    assert_response :success
    columns = response.parsed_body["columns"]
    assert_equal [ [ "Open", 1, %w[Roof] ], [ "Done", 1, %w[Fence] ], [ "No value", 0, [] ] ],
      columns.map { [ it["name"], it["count"], it["rows"].map { |row| row["title"] } ] }
    assert_equal @jobs.status.key, response.parsed_body["field"]

    get page_view_board_path(@jobs.table, @board, format: :json), params: { column: @jobs.done, offset: 0 }
    assert_equal [ 1, %w[Fence] ], response.parsed_body["column"].then { [ it["count"], it["rows"].map { |row| row["title"] } ] }
    get page_view_board_path(@jobs.table, @board, format: :json), params: { column: "opt_nothere123" }
    assert_response :unprocessable_entity
    get page_view_board_path(@jobs.table, @calendar, format: :json)
    assert_response :not_found
  end

  test "dragging a card writes the field through the write path: one change by that member, or a refusal with a sentence" do
    sign_in_as members(:editor)
    assert_difference -> { Change.where(page: @jobs.roof, member: members(:editor)).count }, 1 do
      patch page_values_path(@jobs.roof), as: :json, params: { values: { @jobs.status.key => @jobs.done }, expected: { @jobs.status.key => @jobs.open } }
    end
    assert_response :success
    assert_equal @jobs.done, @jobs.roof.reload.values[@jobs.status.key]
    patch page_move_path(@jobs.roof), as: :json, params: { before_id: @jobs.fence.id }
    assert_response :no_content
    get page_view_board_path(@jobs.table, @board, format: :json), params: { column: @jobs.done }
    assert_equal %w[Roof Fence], response.parsed_body.dig("column", "rows").map { it["title"] }

    # Someone else moved it first: 409, and nothing is written.
    patch page_values_path(@jobs.roof), as: :json, params: { values: { @jobs.status.key => nil }, expected: { @jobs.status.key => @jobs.open } }
    assert_response :conflict
    assert_equal [ "Someone else changed Status while you were editing. Reload to see their change." ], response.parsed_body["errors"]
    assert_equal @jobs.done, @jobs.roof.reload.values[@jobs.status.key]
  end

  test "a card dropped at a place in another column is one write: refused whole when its place is gone" do
    sign_in_as members(:editor)
    gate = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate", @jobs.status.key => "Done" }).row
    patch page_values_path(@jobs.roof), as: :json, params: { values: { @jobs.status.key => @jobs.done }, expected: { @jobs.status.key => @jobs.open }, before_id: gate.id.to_s }
    assert_response :success
    assert_equal [ @jobs.done, %w[Fence Roof Gate] ], [ @jobs.roof.reload.values[@jobs.status.key], @jobs.table.live_rows.order(:position, :id).map(&:title) ]

    Rows::Write.new(members(:owner)).trash(gate)
    assert_no_difference -> { Change.count } do
      patch page_values_path(@jobs.fence), as: :json, params: { values: { @jobs.status.key => @jobs.open }, expected: { @jobs.status.key => @jobs.done }, before_id: gate.id.to_s }
    end
    assert_response :unprocessable_entity
    assert_equal [ "The row it was to go before is in the trash. Reload to see the rows as they are." ], response.parsed_body["errors"]
    assert_equal @jobs.done, @jobs.fence.reload.values[@jobs.status.key]
    patch page_move_path(@jobs.fence), as: :json, params: { before_id: gate.id }
    assert_response :unprocessable_entity
  end

  test "a card dropped on a choice deleted meanwhile is refused in words, never with an id; a half range says so once" do
    sign_in_as members(:editor)
    done = @jobs.done
    Fields::Shape.new(members(:owner), @jobs.table).update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "Open" } ])
    patch page_values_path(@jobs.roof), as: :json, params: { values: { @jobs.status.key => done }, expected: { @jobs.status.key => @jobs.open } }
    assert_equal [ "That choice of Status was deleted. Choose another." ], response.parsed_body["errors"]
    get page_view_board_path(@jobs.table, @board, format: :json), params: { column: done }
    assert_equal [ "That choice of Status was deleted. Choose another." ], response.parsed_body["errors"]

    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { from: "2026-11-01" }
    assert_equal [ "A date range needs a from and a to." ], response.parsed_body["errors"]
  end

  test "a viewer reads both layouts and cannot move, add or edit by request" do
    sign_in_as members(:viewer)
    get page_view_path(@jobs.table, @board)
    assert_select "[data-controller=board][data-board-editable-value=false]"
    get page_view_path(@jobs.table, @calendar)
    assert_select "[data-controller=calendar][data-calendar-editable-value=false]"
    assert_select "summary", text: "Add a board", count: 0

    patch page_values_path(@jobs.roof), as: :json, params: { values: { @jobs.status.key => @jobs.done } }
    assert_response :not_found
    patch page_values_path(@jobs.roof), as: :json, params: { values: { @due.key => "2026-11-29T09:00:00Z" } }
    assert_response :not_found
    patch page_move_path(@jobs.roof), as: :json, params: { before_id: "" }
    assert_response :not_found
    post page_rows_path(@jobs.table), as: :json, params: { values: { @jobs.status.key => @jobs.open } }
    assert_response :not_found
    patch page_view_path(@jobs.table, @board), as: :json, params: { view: { hide_columns: [ @jobs.done ] } }
    assert_response :not_found
    assert_equal [ @jobs.open, nil, [], 2 ], [ @jobs.roof.reload.values[@jobs.status.key], @jobs.roof.values[@due.key], @board.reload.hidden_columns, @jobs.table.live_rows.count ]
  end

  test "the calendar's JSON: the rows in a range, the rows with no date, and a refused range" do
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @due.key => "2026-11-29T14:02:00Z" })
    sign_in_as members(:viewer)
    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { from: "2026-11-01T00:00:00-05:00", to: "2026-12-01T00:00:00-05:00" }
    assert_equal [ [ "Roof" ], 1 ], response.parsed_body.then { [ it["rows"].map { |row| row["title"] }, it["total"] ] }
    assert_equal "2026-11-29T14:02:00Z", response.parsed_body.dig("rows", 0, "values", @due.key)
    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { undated: 1 }
    assert_equal %w[Fence], response.parsed_body["rows"].map { it["title"] }
    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { from: "later", to: "2026-12-01" }
    assert_response :unprocessable_entity
  end

  test "10,000 rows: the board's first read sends a bounded number of cards, a calendar month only its own rows" do
    days = (Date.new(2026, 1, 1)..Date.new(2026, 12, 31)).to_a
    rows = 10_000.times.map do |i|
      { @jobs.name.key => "Row #{i}", @jobs.status.key => [ @jobs.open, @jobs.done, nil ][i % 3], @due.key => "#{days[i % days.size].iso8601}T12:00:00Z" }.compact
    end
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, rows)
    sign_in_as members(:viewer)

    get page_view_board_path(@jobs.table, @board, format: :json)
    columns = response.parsed_body["columns"]
    assert_equal [ 3335, 3334, 3333 ], columns.map { it["count"] }
    assert_equal 150, columns.sum { it["rows"].size }

    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { from: "2026-02-01", to: "2026-03-01" }
    february = 10_000.times.count { days[it % days.size].month == 2 }
    assert_equal february, response.parsed_body["total"]
    assert response.parsed_body["rows"].all? { it["values"][@due.key].start_with?("2026-02-") }
  end

  test "only an owner sets the first day of the week" do
    sign_in_as members(:editor)
    patch workspace_path, params: { workspace: { week_start: 1 } }
    assert_response :not_found
    assert_equal 0, Workspace.current.week_start

    sign_out
    sign_in_as members(:owner)
    get workspace_path
    assert_select "select[name='workspace[week_start]'] option[selected]", "Sunday"
    patch workspace_path, params: { workspace: { week_start: 1 } }
    assert_redirected_to workspace_path
    assert_equal "Weeks now start on Monday.", flash[:notice]
    get page_view_path(@jobs.table, @calendar)
    assert_select "[data-calendar-week-start-value='1']"
    patch workspace_path, params: { workspace: { week_start: 9 } }
    assert_equal "Week start must be a day of the week", flash[:alert]
  end

  test "only an owner sets the time zone, from the list" do
    sign_in_as members(:editor)
    patch workspace_path, params: { workspace: { time_zone: "Asia/Tokyo" } }
    assert_response :not_found

    sign_out
    sign_in_as members(:owner)
    get workspace_path
    assert_select "select[name='workspace[time_zone]'] option[selected][value='Etc/UTC']"
    assert_select "select[name='workspace[time_zone]'] option[value='America/New_York']", "(GMT-05:00) Eastern Time (US & Canada)"
    patch workspace_path, params: { workspace: { time_zone: "America/New_York" } }
    assert_redirected_to workspace_path
    assert_equal "The workspace's time zone is now America/New_York. Formulas that read today's date are worked out again.", flash[:notice]
    assert_equal "America/New_York", Datum.time_zone.tzinfo.name
    patch workspace_path, params: { workspace: { time_zone: "Nowhere/Atall" } }
    assert_equal "Time zone must be a time zone from the list", flash[:alert]
    patch workspace_path(format: :json), params: { workspace: { time_zone: [ "x" ] } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Time zone must be a time zone from the list." ], response.parsed_body["errors"]
    assert_equal "America/New_York", Workspace.current.zone_name
  end

  test "private filters and sorts override board and calendar JSON queries for viewers without changing the view" do
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @due.key => "2026-11-10T12:00:00Z" })
    write.update(@jobs.fence, { @due.key => "2026-11-15T12:00:00Z" })
    sign_in_as members(:viewer)

    # Board filtered privately to Done hides Roof from Open.
    get page_view_board_path(@jobs.table, @board, format: :json), params: {
      filters: [ { field: @jobs.name.key, op: "is", value: "Fence" } ].to_json
    }
    assert_response :ok
    counts = response.parsed_body["columns"].to_h { [ it["id"], it["count"] ] }
    assert_equal 0, counts[@jobs.open]
    assert_equal 1, counts[@jobs.done]
    assert_empty @board.reload.filters

    # Calendar filtered privately to Roof hides Fence.
    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: {
      from: "2026-11-01T00:00:00Z", to: "2026-12-01T00:00:00Z",
      filters: [ { field: @jobs.status.key, op: "is", value: @jobs.open } ].to_json
    }
    assert_response :ok
    assert_equal %w[Roof], response.parsed_body["rows"].map { it["title"] }
    assert_empty @calendar.reload.filters

    # Malformed filter JSON on board/calendar is refused with 422.
    get page_view_board_path(@jobs.table, @board, format: :json), params: { filters: "{" }
    assert_response :unprocessable_entity
    get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { from: "2026-11-01", to: "2026-12-01", filters: "{" }
    assert_response :unprocessable_entity
  end
end

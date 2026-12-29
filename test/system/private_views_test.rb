require "application_system_test_case"

# Private view changes (#77, #102): trying a filter, sort, group, row height,
# which fields show and their order, widths, frozen fields or summaries
# changes only what this member sees (viewers included) until an editor
# chooses "Save for everyone" or anyone clicks "Reset".
class PrivateViewsTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "80", @jobs.status.key => "Open" })
  end

  test "an editor's filter and sort stay private until Save for everyone, survive reload, and Reset restores the shared view" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_text "3 rows"

    using_session(:owner) do
      sign_in_as members(:owner)
      visit page_path(@jobs.table)
      assert_selector "[data-live=connected]"
      assert_text "3 rows"
    end

    # Apply a private filter and private sort.
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Open", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape

    click_on "Sort"
    within("[role=dialog][aria-label=Sorts]") do
      click_on "Add a sort"
      select "Price", from: "Field"
      select "Ascending", from: "Direction"
      assert_text "Only for you."
    end
    send_keys :escape

    assert_text "2 rows"
    assert_titles %w[Gate Roof]
    assert_text "Only for you"
    assert_button "Save for everyone"
    assert_button "Reset"
    assert_empty @jobs.table.default_view.reload.filters
    assert_empty @jobs.table.default_view.reload.sorts

    # Another member still sees the untouched shared view.
    using_session(:owner) do
      assert_text "3 rows"
      assert_no_text "Only for you"
    end

    # Private filter and sort survive a page reload in the same tab.
    visit page_path(@jobs.table)
    assert_text "2 rows"
    assert_titles %w[Gate Roof]
    assert_button "Save for everyone"

    # Save for everyone persists to the shared view and updates the owner live.
    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_no_button "Save for everyone"
    assert_no_button "Reset"
    assert_equal [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ], @jobs.table.default_view.reload.filters
    assert_equal [ { "field" => @jobs.price.key, "direction" => "asc" } ], @jobs.table.default_view.reload.sorts

    using_session(:owner) do
      assert_text "2 rows"
      assert_titles %w[Gate Roof]
    end

    # Removing the filter privately and clicking Reset restores the saved filter.
    click_on "Filter: 1"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Remove"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "3 rows"
    assert_button "Reset"

    click_on "Reset"
    assert_text "Reset to the shared view."
    assert_text "2 rows"
    assert_no_button "Reset"
  end

  test "a viewer filters and sorts privately in grid, board and calendar without changing the shared view" do
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-10" })
    Rows::Write.new(members(:owner)).update(@jobs.fence, { due.key => "2026-11-12" })
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "Board").view
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "Calendar").view

    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_text "3 rows"
    assert_button "Filter"
    assert_button "Sort"
    assert_button "Fields"
    assert_button "Group"
    assert_no_button "Save for everyone"

    # Grid private filter + sort + reset.
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Open", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "2 rows"
    assert_text "Only for you"
    assert_button "Reset"
    assert_no_button "Save for everyone"
    assert_empty @jobs.table.default_view.reload.filters

    click_on "Reset"
    assert_text "3 rows"
    assert_no_button "Reset"

    # Board private filter + reset.
    visit page_view_path(@jobs.table, board)
    assert_selector ".board-column .card", count: 3
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Done", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_selector ".board-column .card", count: 1
    assert_selector ".board-column .card", text: "Fence"
    assert_no_button "Save for everyone"
    assert_empty board.reload.filters
    # The export link exports the board as this member has it.
    assert_includes find_link("Export this view to CSV")[:href], "filters"

    click_on "Reset"
    assert_selector ".board-column .card", count: 3
    assert_equal page_view_export_path(@jobs.table, board), URI(find_link("Export this view to CSV")[:href]).request_uri

    # Calendar private filter + reset.
    visit page_view_path(@jobs.table, calendar, month: "2026-11")
    assert_selector ".calendar-grid .calendar-entry", count: 2
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Open", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_selector ".calendar-grid .calendar-entry", count: 1
    assert_selector ".calendar-grid .calendar-entry", text: "Roof"
    assert_no_button "Save for everyone"
    assert_empty calendar.reload.filters
    assert_includes find_link("Export this view to CSV")[:href], "filters"

    click_on "Reset"
    assert_selector ".calendar-grid .calendar-entry", count: 2
    assert_equal page_view_export_path(@jobs.table, calendar), URI(find_link("Export this view to CSV")[:href]).request_uri
  end

  test "Save for everyone keeps filters another editor saved while this member had a private draft" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_text "3 rows"

    # Editor adds a private filter on Status = Open.
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Open", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "2 rows"

    # Another editor saves a different filter (Price > 100) to the shared view.
    view = @jobs.table.default_view
    Views::Edit.new(members(:owner), @jobs.table).update(view, "add_filters" => [ { "field" => @jobs.price.key, "op" => ">", "value" => "100" } ])

    # Reload so the editor's client definitely has the updated shared view alongside its sessionStorage draft.
    visit page_path(@jobs.table)
    assert_text "2 rows"
    assert_button "Save for everyone"

    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_no_button "Save for everyone"
    assert_text "1 row"
    assert_titles %w[Roof]

    saved = view.reload.filters.map { it.values_at("field", "op", "value") }
    assert_includes saved, [ @jobs.price.key, ">", "100" ]
    assert_includes saved, [ @jobs.status.key, "is", @jobs.open ]
  end

  test "reordering existing sorts from a column header persists on Save for everyone" do
    view = @jobs.table.default_view
    view.update!(sorts: [
      { field: @jobs.name.key, direction: "asc" },
      { field: @jobs.price.key, direction: "asc" }
    ])

    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_titles %w[Fence Gate Roof]

    # Clicking Sort ascending on Price moves it ahead of Name (same fields & directions, new order).
    find("[role=columnheader]", text: "Price").click
    within("[role=menu]") { click_on "Sort ascending" }
    assert_titles %w[Gate Fence Roof]
    assert_button "Save for everyone"

    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_no_button "Save for everyone"
    assert_equal [ [ @jobs.price.key, "asc" ], [ @jobs.name.key, "asc" ] ],
      view.reload.sorts.map { it.values_at("field", "direction") }
  end

  test "a stale private filter on a deleted or retyped field recovers cleanly on grid and board" do
    notes = add_field(@jobs.table, "Notes", "text")
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "Board").view

    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_text "3 rows"

    # Put a private filter on Notes (contains "xyz") in both grid and board.
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Notes", from: "Field"
      select "contains", from: "Operator"
      fill_in "Value", with: "xyz"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "0 rows"

    visit page_view_path(@jobs.table, board)
    assert_selector ".board-column .card", count: 3
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Notes", from: "Field"
      select "contains", from: "Operator"
      fill_in "Value", with: "xyz"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_selector ".board-column .card", count: 0

    # Retype Notes to number (so `contains` is no longer a valid operator) while away from the grid.
    Fields::Shape.new(members(:owner), @jobs.table).retype(notes, type: "number")

    # Grid recovers from the 422 on initial load, resets the stale private filter, and shows all rows.
    visit page_path(@jobs.table)
    assert_text "3 rows"
    assert_text "Your own changes to this view were reset."
    assert_no_button "Save for everyone"

    # Board also recovers cleanly from the 422 on initial load.
    visit page_view_path(@jobs.table, board)
    assert_selector ".board-column .card", count: 3
    assert_text "Private filters and sorts were reset."
    assert_no_button "Save for everyone"
  end

  test "row height, fields and group are private until Save for everyone saves them all at once, and Reset drops them" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_text "3 rows"
    using_session(:owner) do
      sign_in_as members(:owner)
      visit page_path(@jobs.table)
      assert_selector "[data-live=connected]"
    end

    click_on "Row height"
    within("[role=dialog]") do
      choose "Tall (4 lines)"
      assert_text "Only for you."
    end
    send_keys :escape
    click_on "Fields"
    within("[role=dialog]") do
      uncheck "Price"
      assert_text "Only for you."
    end
    send_keys :escape
    click_on "Group"
    within("[role=dialog][aria-label=Group]") do
      select "Status", from: "Group by"
      assert_text "Only for you."
    end
    send_keys :escape

    assert_selector ".grid.grid--height-tall"
    assert_no_selector "[role=columnheader]", text: "Price"
    assert_selector ".grid-row--group", count: 2
    assert_selector ".grid-toolbar__private-label", exact_text: "Group: Status · Fields: 1 hidden · Row height: Tall · Only for you"
    assert_equal [ "compact", [], nil ], view_settings

    using_session(:owner) do
      assert_selector ".grid.grid--height-compact"
      assert_selector "[role=columnheader]", text: "Price"
      assert_no_selector ".grid-row--group"
    end

    # They survive a reload in the tab, and the export link exports the view as this member has it.
    visit page_path(@jobs.table)
    assert_selector ".grid.grid--height-tall"
    assert_no_selector "[role=columnheader]", text: "Price"
    assert_includes find_link("Export this view to CSV")[:href], "hidden_fields"
    assert_includes find_link("Export this view to CSV")[:href], "group_by"

    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_no_button "Save for everyone"
    wait_for { view_settings == [ "tall", [ @jobs.price.key ], { "field" => @jobs.status.key, "direction" => "asc" } ] }
    assert_not_includes find_link("Export this view to CSV")[:href], "?"
    using_session(:owner) do
      assert_selector ".grid.grid--height-tall"
      assert_no_selector "[role=columnheader]", text: "Price"
      assert_selector ".grid-row--group", count: 2
    end

    # A change taken back by Reset never reaches the view.
    click_on "Fields: 1 hidden"
    within("[role=dialog]") { check "Price" }
    send_keys :escape
    click_on "Row height: Tall"
    within("[role=dialog]") { choose "Compact (1 line)" }
    send_keys :escape
    assert_selector "[role=columnheader]", text: "Price"
    assert_selector ".grid-toolbar__private-label", exact_text: "Fields: none hidden · Row height: Compact · Only for you"
    click_on "Reset"
    assert_text "Reset to the shared view."
    assert_selector ".grid.grid--height-tall"
    assert_no_selector "[role=columnheader]", text: "Price"
    assert_no_button "Reset"
  end

  test "a viewer's row height, fields and group are private and survive a reload, with no Save" do
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_text "3 rows"
    click_on "Group"
    within("[role=dialog][aria-label=Group]") { select "Status", from: "Group by" }
    send_keys :escape
    click_on "Fields"
    within("[role=dialog]") { uncheck "Price" }
    send_keys :escape
    click_on "Row height"
    within("[role=dialog]") { choose "Medium (2 lines)" }
    send_keys :escape
    assert_selector ".grid-row--group", count: 2
    assert_text "Only for you"
    assert_no_button "Save for everyone"

    visit page_path(@jobs.table)
    assert_selector ".grid.grid--height-medium"
    assert_selector ".grid-row--group", count: 2
    assert_no_selector "[role=columnheader]", text: "Price"
    assert_button "Reset"
    assert_equal [ "compact", [], nil ], view_settings
  end

  test "the panels mark the filters and sorts that are this member's own, and an empty grid offers Reset" do
    view = @jobs.table.default_view
    Views::Edit.new(members(:owner), @jobs.table).update(view, "filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ],
      "sorts" => [ { "field" => @jobs.name.key, "direction" => "asc" } ])
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_text "2 rows"

    click_on "Filter: 1"
    within("[role=dialog][aria-label=Filters]") do
      assert_no_selector ".grid-toolbar__mine"
      click_on "Add a filter"
      all("select[aria-label=Field]").last.select "Price"
      all("select[aria-label=Operator]").last.select ">"
      all("input[aria-label=Value]").last.fill_in with: "5000"
      assert_text "Only for you."
      assert_selector ".grid-toolbar__mine", text: "Only for you", count: 1
      assert_selector ".popup__row:nth-child(2) .grid-toolbar__mine"
    end
    send_keys :escape
    assert_selector ".grid-toolbar__private-label", exact_text: "Filter: 2 · Only for you"

    # No row matches the member's own filter: the empty grid offers Reset.
    assert_text "No rows match this view's filters."
    within(".grid-empty") { click_on "Reset" }
    assert_text "2 rows"
    assert_no_text "No rows match this view's filters."

    click_on "Sort: 1"
    within("[role=dialog][aria-label=Sorts]") do
      click_on "Remove"
      assert_text "1 of the view's sorts is off for you."
      click_on "Add a sort"
      assert_no_text "off for you" # the view's sort again
      select "Price", from: "Field"
      assert_text "1 of the view's sorts is off for you."
      assert_selector ".grid-toolbar__mine", text: "Only for you", count: 1
    end
    send_keys :escape
    assert_equal [ { "field" => @jobs.name.key, "direction" => "asc" } ], view.reload.sorts
  end

  test "widths, frozen fields, order and summaries are private until saved too" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_text "3 rows"
    find(:grid_header, "Status").click
    within("[role=menu]") { click_on "Move left" }
    %w[Name Status Price].each_with_index do |name, index|
      assert_selector :grid_header, name, column: index + 1
    end
    find(:grid_header, "Status").click
    within("[role=menu]") { click_on "Wider" }
    assert_selector ".grid-toolbar__private-label", text: "Field widths"
    find(:grid_header, "Status").click
    within("[role=menu]") { click_on "Freeze up to here" }
    assert_selector ".grid-toolbar__private-label", text: "Frozen fields: 2"
    find(".grid-summary [data-summary-field='#{@jobs.price.key}']").click
    find("[role=menuitem]", text: "Average").click
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Avg/
    assert_selector ".grid-toolbar__private-label", exact_text: "Field order · Field widths · Frozen fields: 2 · Summaries · Only for you"
    view = @jobs.table.default_view.reload
    assert_equal [ [], {}, 1 ], [ view.field_order, view.field_widths, view.frozen_fields ]
    assert_not_equal "avg", view.summaries[@jobs.price.key]

    click_on "Save for everyone"
    assert_text "Saved for everyone."
    wait_for { @jobs.table.default_view.reload.frozen_fields == 2 }
    view = @jobs.table.default_view.reload
    assert_equal @jobs.status.key, view.field_order.first
    assert_equal 220, view.field_widths[@jobs.status.key]
    assert_equal "avg", view.summaries[@jobs.price.key]
  end

  test "a private group on a field deleted since is reset with a sentence" do
    notes = add_field(@jobs.table, "Notes", "text")
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    click_on "Group"
    within("[role=dialog][aria-label=Group]") { select "Notes", from: "Group by" }
    send_keys :escape
    assert_selector ".grid-row--group"
    Fields::Shape.new(members(:owner), @jobs.table).delete(notes)

    visit page_path(@jobs.table)
    assert_text "3 rows"
    assert_text "Your own changes to this view were reset."
    assert_no_selector ".grid-row--group"
    assert_no_button "Reset"
  end

  private
    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end

    def view_settings
      view = @jobs.table.default_view.reload
      [ view.row_height, view.hidden_fields, view.group_by ]
    end

    def assert_titles(expected)
      titles = -> {
        page.evaluate_script(<<~JS)
          [ ...document.querySelectorAll("[role=row][data-row]") ].filter(row => row.dataset.row)
            .sort((a, b) => Number(a.getAttribute("aria-rowindex")) - Number(b.getAttribute("aria-rowindex")))
            .map(row => row.querySelector(".grid-cell__title")?.textContent)
        JS
      }
      deadline = Time.current + Capybara.default_max_wait_time
      sleep 0.05 until titles.() == expected || Time.current > deadline
      assert_equal expected, titles.()
    end
end

require "application_system_test_case"

# Private filters and sorts (#77): trying a filter or sort changes only what
# this member sees (viewers included) until an editor chooses "Save for
# everyone" or anyone clicks "Reset".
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
    assert_no_button "Fields"
    assert_no_button "Group"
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

    click_on "Reset"
    assert_selector ".board-column .card", count: 3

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

    click_on "Reset"
    assert_selector ".calendar-grid .calendar-entry", count: 2
  end

  private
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

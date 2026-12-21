require "application_system_test_case"

# A grouped grid: each heading says which group it is however far the grid is
# scrolled sideways, and the keyboard never stops on a group's summary line.
class GridGroupsTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @extra = 8.times.map { add_field(@jobs.table, "Note #{it + 1}", "text") }
    @view = @jobs.table.default_view
  end

  test "group headings stay in sight when the grid is scrolled sideways, at every row height and with frozen fields" do
    sign_in_as members(:editor)
    [ [ "compact", 1 ], [ "medium", 2 ], [ "tall", 3 ] ].each do |height, frozen|
      @view.update!(group_by: { field: @jobs.status.key }, row_height: height, frozen_fields: frozen)
      visit page_path(@jobs.table)
      assert_selector ".grid-row--group", count: 2
      page.execute_script("document.querySelector('.grid-viewport').scrollLeft = 100000")
      assert page.evaluate_script("document.querySelector('.grid-viewport').scrollLeft") > 200, "the grid scrolls sideways"
      wait_for { headings_in_sight? }
      assert headings_in_sight?, "#{height}, #{frozen} frozen: #{headings}"
      assert_equal [ "Open 1 row", "Done 1 row" ], all(".grid-row--group").map { it.text.squish }
    end
  end

  test "arrow keys, Page Down and Ctrl+End skip a group's summary line" do
    @view.update!(group_by: { field: @jobs.status.key }, summaries: { @jobs.price.key => "sum" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector ".grid-row--group-summary", count: 2
    enter_grid

    send_keys [ :control, :end ]
    assert_focus_on @jobs.fence, (@extra.last.then { column_of(it.name) })
    send_keys [ :control, :home ]
    assert_focus_on_group "Open"
    send_keys :down
    assert_focus_on @jobs.roof, "1"
    send_keys :down
    assert_focus_on_group "Done"
    send_keys :up
    assert_focus_on @jobs.roof, "1"
    send_keys :page_down
    assert_focus_on @jobs.fence, "1"
  end

  private
    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=treegrid] :focus"
    end

    def column_of(name) = find("[role=columnheader][aria-colindex]", exact_text: name)["aria-colindex"]

    # The focused element is the active cell, in row's line and that column.
    def assert_focus_on(row, column)
      assert_selector "[role=row][data-row='#{row.id}'] .grid-cell--active[aria-colindex='#{column}']:focus"
    end

    def assert_focus_on_group(name)
      assert_selector ".grid-row--group .grid-cell--active:focus", text: name
    end

    # Each heading's name and count lie inside the grid's visible width.
    def headings
      page.evaluate_script(<<~JS)
        (() => {
          const frame = document.querySelector(".grid-viewport").getBoundingClientRect()
          return [ ...document.querySelectorAll(".grid-row--group") ].map(row => {
            const name = row.querySelector(".grid-group__name").getBoundingClientRect()
            const count = row.querySelector(".grid-group__name + .label").getBoundingClientRect()
            return { left: name.left - frame.left, right: frame.right - count.right, height: name.height }
          })
        })()
      JS
    end

    def headings_in_sight?
      headings.all? { it["left"] >= 0 && it["right"] >= 0 && it["height"] > 0 }
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
    end
end

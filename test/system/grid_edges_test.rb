require "application_system_test_case"

# The grid when things move under it: rows re-sorted, trashed or re-read
# while a cell is being edited, a block that fails to load, selections that
# reach rows the browser has not loaded, pasting into a selection, and
# grouping by a checkbox.
class GridEdgesTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  setup do
    @jobs = create_jobs_table
  end

  test "an edit open while another member re-sorts its row out of the loaded rows is still saved" do
    seed_rows(450)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, @jobs.price, "77"

    # Name, Z to A: the 450 "Seeded" rows come first and Roof falls to place 450, a block not read.
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "sorts" => [ { "field" => @jobs.name.key, "direction" => "desc" } ])
    assert_selector "[role=row][aria-rowindex='2'] .grid-cell__title", text: "Seeded 99"
    assert_no_selector "[role=row][data-row='#{@jobs.roof.id}']"
    assert_equal "77", find(".grid-editor input").value
    send_keys :enter

    assert_value @jobs.roof, @jobs.price, 77
  end

  test "after an edit the active cell follows its row, and Enter moves down only to the row that was below it" do
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, @jobs.price, "77"

    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "sorts" => [ { "field" => @jobs.name.key, "direction" => "asc" } ])
    assert_selector "[role=row][data-row='#{@jobs.fence.id}'][aria-rowindex='2']" # Fence, Gate, Roof now
    send_keys :enter

    assert_value @jobs.roof, @jobs.price, 77
    assert_selector "[role=row][data-row='#{@jobs.roof.id}'] .grid-cell--active"
  end

  test "an edit committed while the rows are being read again (slowly) is still saved" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    slow_rows_requests(2_000)
    start_editing @jobs.fence, @jobs.price, "12"

    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "sorts" => [ { "field" => @jobs.price.key, "direction" => "desc" } ])
    assert_selector "[role=row].grid-row--loading"
    send_keys :enter

    assert_value @jobs.fence, @jobs.price, 12
    assert_selector "[role=row][data-row='#{@jobs.fence.id}'] .grid-cell--active"
  end

  test "an edit of a row another member trashes says so and gives the text back" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, @jobs.price, "99"

    Rows::Write.new(members(:owner)).trash(@jobs.roof)
    assert_no_selector "[role=row][data-row='#{@jobs.roof.id}']"
    assert_equal "99", find(".grid-editor input").value
    send_keys :enter

    assert_text "Not saved: this row was moved to the trash, or you can no longer change it. Your text: “99”"
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)
  end

  test "a block that fails to load is tried again, says so meanwhile, and shows its rows when it loads" do
    seed_rows(400)
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", minimum: 2
    page.execute_script(<<~JS)
      window.failures = 2
      const original = window.fetch
      window.fetch = (url, options) => {
        if (String(url).includes("offset=200") && window.failures > 0) {
          window.failures--
          return Promise.resolve(new Response("{}", { status: 500, headers: { "Content-Type": "application/json" } }))
        }
        return original(url, options)
      }
    JS
    page.execute_script("document.querySelector('[role=grid]').scrollTop = 250 * 32")
    assert_text "Could not load these rows. Trying again…"
    assert_button "Try now"
    assert_selector "[role=row][data-row] .grid-cell__title", text: "Seeded 250", wait: 15
    assert_no_text "Could not load these rows"
    assert_equal 0, page.evaluate_script("window.failures")
  end

  test "Delete on a selection reaching rows not loaded clears them all, in the background, after asking" do
    seed_rows(1_200)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    enter_grid
    send_keys :right, [ :shift, :control, :end ]
    assert_text "2,404 cells selected" # 1,202 rows by Price and Status

    perform_enqueued_jobs do # the clear's job runs as the request enqueues it
      accept_confirm("Clear 2,404 cells?") { send_keys :delete }
      assert_text "Cleared 1,204 values.", wait: 30 # the prices of 1,202 rows and two statuses
    end
    assert_equal 0, Page.rows.where(parent_id: @jobs.table.id).where("json_extract(vals, ?) IS NOT NULL OR json_extract(vals, ?) IS NOT NULL",
      "$.\"#{@jobs.price.key}\"", "$.\"#{@jobs.status.key}\"").count
    assert_equal "Roof", @jobs.roof.reload.title
  end

  test "copying a selection reaching rows not loaded loads them and copies all of it" do
    seed_rows(1_000)
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    enter_grid
    send_keys [ :shift, :control, :end ], [ :shift, :left ], [ :shift, :left ]
    page.execute_script("window.copied = null; Object.defineProperty(navigator, 'clipboard', { value: { writeText: text => { window.copied = text; return Promise.resolve() } } })")
    page.execute_script(<<~JS)
      const data = new DataTransfer()
      document.activeElement.dispatchEvent(new ClipboardEvent("copy", { clipboardData: data, bubbles: true, cancelable: true }))
    JS
    assert_text "Copied 1,002 cells."
    lines = page.evaluate_script("window.copied").split("\n")
    assert_equal [ 1_002, "Roof", "Seeded 999" ], [ lines.size, lines.first, lines.last ]
  end

  test "pasting fills the selection: one value, a block that fits it, or once from the top left" do
    rows = [ @jobs.roof, @jobs.fence ] + seed_rows(2)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    send_keys :right, [ :shift, :down ], [ :shift, :down ], [ :shift, :down ]
    paste "5"
    wait_for { rows.map { it.reload.value(@jobs.price) } == [ 5, 5, 5, 5 ] }

    paste "1\n2"
    wait_for { rows.map { it.reload.value(@jobs.price) } == [ 1, 2, 1, 2 ] }
    assert_selected_lines 0..3

    paste "7\n8\n9"
    wait_for { rows.map { it.reload.value(@jobs.price) } == [ 7, 8, 9, 2 ] }
    assert_selected_lines 0..2
  end

  test "after a paste the pasted area is selected from its top, whichever way the selection was made" do
    rows = [ @jobs.roof, @jobs.fence ] + seed_rows(3)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid

    send_keys :right, [ :shift, :down ]
    paste "3\n4"
    wait_for { rows.first(2).map { it.reload.value(@jobs.price) } == [ 3, 4 ] }
    assert_selected_lines 0..1

    send_keys :down, :down, [ :shift, :up ]
    paste "6\n7"
    wait_for { rows.values_at(2, 3).map { it.reload.value(@jobs.price) } == [ 6, 7 ] }
    assert_selected_lines 2..3
  end

  test "grouping by a checkbox makes a Ticked and a Not ticked group" do
    paid = add_field(@jobs.table, "Paid", "checkbox")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { paid.key => true })
    @jobs.table.default_view.update!(group_by: { field: paid.key })
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_equal [ "Ticked 1 row", "Not ticked 1 row" ], all(".grid-row--group").map { it.text.squish }
  end

  test "the row panel's activity: a comment posts inside the panel, and a change made in the grid appears there" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_selector "#notification_bell"
    find("[role=row][data-row='#{@jobs.roof.id}']").hover
    click_on "Open Roof"

    within(".row-panel") do
      assert_selector "#activity"
      editor = find(".comment-form lexxy-editor [contenteditable]")
      editor.click
      editor.send_keys("Check the flashing")
      click_on "Comment"
      assert_selector "#activity .comment__body", text: "Check the flashing"
    end
    assert_current_path page_path(@jobs.table)
    assert_selector "[role=grid]"
    assert_equal "Check the flashing", @jobs.roof.comments.sole.body.to_plain_text

    enter_grid
    send_keys :right, "75", :enter
    within(".row-panel #activity") { assert_text "Price", wait: 10 }
    assert_value @jobs.roof, @jobs.price, 75
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  end

  private
    def seed_rows(count)
      Rows::Write.new(members(:owner)).create_rows(@jobs.table, count.times.map { { @jobs.name.key => "Seeded #{it}", @jobs.price.key => "1" } }).map(&:row)
    end

    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=grid] :focus"
    end

    def column_of(field) = find("[role=columnheader][aria-colindex]", text: field.name)["aria-colindex"]

    # Moves the keyboard to row's cell in field and types into it, leaving the editor open.
    def start_editing(row, field, text)
      enter_grid
      line = find("[role=row][data-row='#{row.id}']")["aria-rowindex"].to_i - 2
      send_keys(*([ :down ] * line), *([ :right ] * (column_of(field).to_i - 1)))
      assert_selector "[role=row][data-row='#{row.id}'] .grid-cell--active[aria-colindex='#{column_of(field)}']"
      send_keys(*text.chars)
      assert_selector ".grid-editor input"
    end

    def slow_rows_requests(ms)
      page.execute_script(<<~JS, ms)
        const delay = arguments[0]
        const original = window.fetch
        window.fetch = (url, options) => String(url).includes("rows.json")
          ? new Promise(resolve => setTimeout(() => resolve(original(url, options)), delay))
          : original(url, options)
      JS
    end

    def paste(text)
      page.execute_script(<<~JS, text)
        const data = new DataTransfer()
        data.setData("text/plain", arguments[0])
        document.activeElement.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
      JS
      assert_text "Pasted"
      page.execute_script("document.querySelector('[data-grid-target=status]').textContent = ''")
    end

    # The lines (0 is the first row) whose Price cell is selected or active.
    def assert_selected_lines(lines)
      price = column_of(@jobs.price)
      selected = all("[role=row][data-row] [aria-colindex='#{price}'][aria-selected=true]").map { it.find(:xpath, "..")["aria-rowindex"].to_i - 2 }
      assert_equal lines.to_a, selected.sort
    end

    def assert_value(row, field, expected)
      wait_for { Page.find(row.id).value(field) == expected }
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end

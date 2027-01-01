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

  test "an edit open when the table is restricted away gives its text back" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, @jobs.price, "77"

    Sharing.new(members(:owner), @jobs.table).restrict
    assert_text "This table is no longer available to you. Reload the page to see what you can. Your edit was not saved. Your text: “77”"
    assert_no_selector ".grid-editor"
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)
  end

  test "an edit open when its field is deleted says so by name and gives its text back" do
    phone = add_field(@jobs.table, "Phone", "phone")
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, phone, "4075550100"

    Fields::Shape.new(members(:owner), @jobs.table).delete(phone)
    assert_text "Not saved: the field Phone was deleted. Your text: “4075550100”"
    assert_no_text phone.key
    assert_no_selector ".grid-editor"
  end

  test "an edit open while another member moves its field stays over that field, and saves to it" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    start_editing @jobs.roof, @jobs.status, "Do"

    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "move_field" => { "field" => @jobs.status.key, "before" => @jobs.price.key })
    assert_selector :grid_header, "Status", column: 2
    header = find(:grid_header, "Status")
    editor = find(".grid-editor")
    assert_in_delta header.native.rect.x, editor.native.rect.x, 3
    assert_equal "Do", find(".grid-editor input").value
    send_keys :enter
    assert_value @jobs.roof, @jobs.status, @jobs.done
  end

  test "text that arrives with no key typed (inserted, or from an input method) opens the editor holding it" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    send_keys :down
    assert_selector "[role=row][data-row='#{@jobs.fence.id}'] .grid-cell--active[contenteditable=true]"

    # Text inserted the way an assistive tool or the browser does it, with no keydown.
    page.execute_script("document.execCommand('insertText', false, '東京')")
    assert_equal "東京", find(".grid-editor input").value
    send_keys :enter
    assert_value @jobs.fence, @jobs.name, "東京"

    # A composition from an input method: its text arrives when it ends.
    send_keys :up, :right
    assert_selector "[role=row][data-row='#{@jobs.roof.id}'] .grid-cell--active[contenteditable=true]"
    page.execute_script(<<~JS)
      const cell = document.activeElement
      cell.dispatchEvent(new CompositionEvent("compositionstart", { bubbles: true, data: "" }))
      cell.dispatchEvent(new CompositionEvent("compositionend", { bubbles: true, data: "55" }))
    JS
    assert_equal "55", find(".grid-editor input").value
    send_keys :enter
    assert_value @jobs.roof, @jobs.price, 55
    assert_selector "[role=row][data-row='#{@jobs.roof.id}'] [aria-colindex='2']", text: "$55.00"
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

  test "a refresh that fails while a block is loading leaves no placeholders: the block is read again and its rows come" do
    seed_rows(1_000)
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_selector "[role=row][data-row]", minimum: 2
    # Rows are slow to come; while window.failing is set, they do not come at all.
    page.execute_script(<<~JS)
      window.failing = false
      const original = window.fetch
      window.fetch = (url, options) => {
        if (!String(url).includes("rows.json")) return original(url, options)
        if (window.failing) return Promise.reject(new TypeError("network down"))
        return new Promise(resolve => setTimeout(() => resolve(original(url, options)), 2500))
      }
    JS
    page.execute_script("document.querySelector('[role=grid]').scrollTop = 700 * 32") # block 3, on its slow way
    assert_selector "[role=row].grid-row--loading"
    page.execute_script("window.failing = true")
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Late" }) # its signal re-reads the rows on screen
    assert_text "Could not load these rows. Trying again…"
    assert_no_text "Not saved"
    page.execute_script("window.failing = false")

    assert_selector "[role=row][data-row] .grid-cell__title", text: "Seeded 698", wait: 15
    assert_no_selector "[role=row].grid-row--loading", wait: 15
    assert_no_text "Could not load these rows"
    page.execute_script("document.querySelector('[role=grid]').scrollTop = 0")
    assert_selector "[role=row][data-row] .grid-cell__title", text: "Roof", wait: 15
    page.execute_script("document.querySelector('[role=grid]').scrollTop = 700 * 32")
    assert_selector "[role=row][data-row] .grid-cell__title", text: "Seeded 698", wait: 15
    assert_no_selector "[role=row].grid-row--loading", wait: 15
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
      answer_confirm("Clear 2,404 cells?", with: "Clear") { send_keys :delete }
      assert_text "Cleared 1,204 values.", wait: 30 # the prices of 1,202 rows and two statuses
    end
    assert_equal 0, Page.rows.where(parent_id: @jobs.table.id).where("json_extract(vals, ?) IS NOT NULL OR json_extract(vals, ?) IS NOT NULL",
      "$.\"#{@jobs.price.key}\"", "$.\"#{@jobs.status.key}\"").count
    assert_equal "Roof", @jobs.roof.reload.title
  end

  test "a large clear that keeps failing says how far it got, and does the rest of the same rows when asked" do
    seed_rows(600)
    calls = 0
    failing = Module.new { define_method(:call) { |chunk| (calls += 1) > 1 ? raise("disk full") : super(chunk) } }
    Rows::Clear.prepend(failing)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    send_keys :right, [ :shift, :control, :end ], [ :shift, :left ]

    perform_enqueued_jobs do # the task, and each retry, runs as it is queued
      send_keys :delete # 602 cells: under the number that asks first
      assert_text "Clearing stopped after 200 of 602 rows. The rest were not changed.", wait: 30
    end
    failing.send(:remove_method, :call)
    perform_enqueued_jobs do
      click_on "Clear the rest"
      assert_text "Cleared 602 values.", wait: 30
    end
    assert_equal 0, Page.rows.where(parent_id: @jobs.table.id).where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count
  ensure
    failing.send(:remove_method, :call) if failing&.method_defined?(:call)
  end

  test "a grid that hears nothing about its clear asks the server where it has got" do
    seed_rows(600)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    page.execute_script(<<~JS)
      const element = document.querySelector("[data-controller=grid]")
      window.Stimulus.getControllerForElementAndIdentifier(element, "grid").grid.listening.then(subscription => subscription.unsubscribe())
    JS
    enter_grid
    send_keys :right, [ :shift, :control, :end ], [ :shift, :left ]
    send_keys :delete
    assert_text "Clearing 602 rows…"

    perform_enqueued_jobs # here, while the grid hears nothing
    assert_text "Cleared 602 values.", wait: 25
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
      editor = rich_text_editor(".comment-form")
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

  test "a filter panel open when a save returns keeps the other member's filter and sort" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    disconnect_grid
    view = @jobs.table.default_view
    Views::Edit.new(members(:owner), @jobs.table).update(view, "add_sorts" => [ { "field" => @jobs.name.key, "direction" => "asc" } ],
      "add_filters" => [ { "field" => @jobs.status.key, "op" => "is_not_empty" } ])

    find(:grid_header, "Price").click
    within("[role=menu]") { click_on "Sort descending" }
    hold_view_save
    click_on "Save for everyone"
    click_on "Filter"
    page.execute_script("window.releaseSave()")
    assert_button "Filter: 1"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      all("select[aria-label=Field]").last.select("Price")
      all("select[aria-label=Operator]").last.select("is not empty")
    end
    send_keys :escape
    click_on "Save for everyone"
    assert_no_button "Save for everyone"
    assert_equal [ [ @jobs.price.key, "desc" ], [ @jobs.name.key, "asc" ] ], view.reload.sorts.map { it.values_at("field", "direction") }
    assert_equal [ [ @jobs.status.key, "is_not_empty" ], [ @jobs.price.key, "is_not_empty" ] ], view.filters.map { it.values_at("field", "op") }
  end

  test "a board sort panel keeps a sort broadcast while it was open" do
    edit = Views::Edit.new(members(:owner), @jobs.table)
    board = edit.create("layout" => "board", "name" => "By status").view
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, board)
    assert_selector "[data-live=connected]"
    assert_selector ".board-column .card"
    click_on "Sort"
    reads = find("[data-controller=board]")["data-reads"]
    edit.update(board, "add_sorts" => [ { "field" => @jobs.price.key, "direction" => "desc" } ])
    assert_button "Sort: 1"
    assert_selector "[data-controller=board]:not([data-reads='#{reads}'])"
    click_on "Add a sort"
    select "Descending", from: "Direction"
    send_keys :escape
    click_on "Save for everyone"
    assert_no_button "Save for everyone"
    assert_equal [ [ @jobs.price.key, "desc" ], [ @jobs.name.key, "desc" ] ], board.reload.sorts.map { it.values_at("field", "direction") }
  end

  test "removing a sort during a save stays private until the next save" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    disconnect_grid
    click_on "Sort"
    click_on "Add a sort"
    send_keys :escape
    hold_view_save
    click_on "Save for everyone"
    click_on "Sort: 1"
    click_on "Remove the sort on Name"
    send_keys :escape
    page.execute_script("window.releaseSave()")
    assert_text "Saved for everyone."
    view = @jobs.table.default_view
    assert_equal @jobs.name.key, view.reload.sorts.sole["field"]
    assert_button "Save for everyone"
    click_on "Save for everyone"
    assert_no_button "Save for everyone"
    assert_empty view.reload.sorts
  end

  private
    def disconnect_grid
      assert_selector "[data-live=connected]"
      page.evaluate_async_script(<<~JS)
        const element = document.querySelector("[data-controller=grid]")
        const grid = window.Stimulus.getControllerForElementAndIdentifier(element, "grid").grid
        grid.listening.then(subscription => subscription.unsubscribe()).then(() => arguments[0](true))
      JS
    end

    def hold_view_save
      page.execute_script(<<~JS)
        const original = window.fetch
        window.fetch = (url, options) => {
          if (options?.method !== "PATCH" || !String(url).includes("/views/")) return original(url, options)
          window.fetch = original
          return new Promise(resolve => { window.releaseSave = () => resolve(original(url, options)) })
        }
      JS
    end

    def seed_rows(count)
      Rows::Write.new(members(:owner)).create_rows(@jobs.table, count.times.map { { @jobs.name.key => "Seeded #{it}", @jobs.price.key => "1" } }).map(&:row)
    end

    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=grid] :focus"
    end

    def column_of(field) = find(:grid_header, field.name)["aria-colindex"]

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

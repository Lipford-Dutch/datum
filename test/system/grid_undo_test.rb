require "application_system_test_case"

# Ctrl+Z in the grid: a change that can no longer be undone is dropped so the
# ones before it still can be, the history outlives a reload of the rows, and
# undoing a paste that added rows takes those rows away again.
class GridUndoTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
  end

  test "an undo refused because the cell changed since is dropped, and the next one undoes the change before it" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    edit "Roof", "Price", "99"
    assert_value @jobs.roof, @jobs.price, 99
    edit "Fence", "Price", "77"
    assert_value @jobs.fence, @jobs.price, 77
    Rows::Write.new(members(:owner)).update(@jobs.fence, { @jobs.price.key => 30 })

    send_keys [ :control, "z" ]
    assert_text "That change can't be undone: someone has edited the cell since."
    send_keys [ :control, "z" ]
    assert_text "Change undone."
    assert_value @jobs.roof, @jobs.price, 1200
    assert_value @jobs.fence, @jobs.price, 30
  end

  test "a change heard while the rows are being read shows, and keeps the offer to refresh" do
    @jobs.table.default_view.update!(sorts: [ { "field" => @jobs.price.key, "direction" => "asc" } ])
    owner = Rows::Write.new(members(:owner))
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_selector "[role=row][data-row]", count: 2

    hold_answers
    gate = owner.create(@jobs.table, @jobs.name.key => "Gate", @jobs.price.key => 9000).row
    settled { page.evaluate_script("window.answered === true") }
    owner.update(gate, { @jobs.price.key => 5 })
    assert_text "Rows have changed"
    page.execute_script("window.letGo()")
    assert_selector "[role=row][data-row='#{gate.id}']", text: "$5.00"
    assert_text "Rows have changed"

    click_on "Refresh"
    assert_no_text "Rows have changed"
    settled { all("[role=row][data-row]").first["data-row"] == gate.id.to_s }
    assert_equal gate.id.to_s, all("[role=row][data-row]").first["data-row"]
  end

  test "a field added while the rows are being read shows, whichever other changes come just before or after it" do
    trees = create_jobs_table(title: "Trees", names: %w[Oak Elm])
    link = add_field(@jobs.table, "Tree", "link", { "table" => trees.table.id })
    owner = Rows::Write.new(members(:owner))
    # A linked row makes the grid read the rows again; the price shows it was heard.
    linked = ->(price) do
      owner.update(@jobs.roof, { link.key => [ trees.roof.id ], @jobs.price.key => price })
      assert_selector "[data-row='#{@jobs.roof.id}']", text: "$#{price}.00"
    end
    field = ->(name) do
      asked = page.evaluate_script("window.asked")
      add_field(@jobs.table, name, "text")
      wait_until("window.asked > #{asked}")
    end
    row = -> do
      asked = page.evaluate_script("window.asked")
      owner.create(@jobs.table, @jobs.name.key => "Shed")
      wait_until("window.asked > #{asked}")
    end

    sign_in_as members(:editor)
    { "Before" => -> { field.call("Before"); linked.call(701) },
      "After" => -> { linked.call(702); field.call("After") },
      "With a new row" => -> { field.call("With a new row"); row.call } }.each do |name, changes|
      visit page_path(@jobs.table)
      assert_selector "[data-live=connected]"
      assert_selector "[role=row][data-row]", minimum: 2
      hold_answers
      gate = owner.create(@jobs.table, @jobs.name.key => "Gate #{name}").row
      wait_until("window.answered === true")
      hold_short_timers
      changes.call
      page.execute_script("window.letGo()")
      assert_selector "[role=row][data-row='#{gate.id}']"
      page.execute_script("window.letTimersGo()")
      assert_selector :grid_header, name
    end
  end

  # The phone's list, the board and the calendar read the fields as the grid does.
  { "list" => "grid", "board" => "layout", "calendar" => "layout" }.each do |kind, name|
    test "a field added just before a row changes reaches the #{kind}" do
      due = add_field(@jobs.table, "Due", "date")
      owner = Rows::Write.new(members(:owner))
      owner.update(@jobs.roof, { due.key => Clock.today.iso8601 })
      settings = { "board" => { "group_by" => { "field" => @jobs.status.key, "direction" => "asc" } }, "calendar" => { "date_field" => due.key } }[kind]
      sign_in_as members(:editor)
      viewport(390, 844) unless settings
      visit settings ? page_view_path(@jobs.table, Views::Edit.new(members(:owner), @jobs.table).create("layout" => kind, "name" => "Jobs", **settings).view) : page_path(@jobs.table)
      assert_selector "[data-controller~=#{settings ? kind : "grid"}][data-live=connected]"
      assert_text "Roof"
      view = "window.Stimulus.controllers.find(c => c.identifier === '#{settings ? kind : "grid"}').#{name}"
      hold_short_timers
      added = add_field(@jobs.table, "Colour", "text")
      wait_until("window.asked > 0")
      asked = page.evaluate_script("window.asked")
      owner.update(@jobs.fence, { @jobs.price.key => 5 })
      wait_until("window.asked > #{asked}")
      # In the middle of a drag, the board and the calendar wait for the drop.
      page.execute_script("#{view}.dragging = true") if settings
      page.execute_script("window.letTimersGo()")
      page.execute_script("#{view}.dragging = false; #{view}.release()") if settings
      wait_until("#{view}.fields.some(field => field.key === '#{added.key}')")
    end
  end

  test "a row filtered away while the rows are being read goes, and the grid offers to refresh" do
    @jobs.table.default_view.update!(filters: [ { field: @jobs.price.key, op: "<", value: 5000 } ])
    owner = Rows::Write.new(members(:owner))
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"
    assert_selector "[role=row][data-row]", count: 2

    hold_answers(ask_first: false)
    gate = owner.create(@jobs.table, @jobs.name.key => "Gate", @jobs.price.key => 10).row
    wait_until("window.answered === true")
    owner.update(@jobs.fence, { @jobs.price.key => 9000 })
    assert_selector "[role=row][data-row='#{@jobs.fence.id}']", text: "$9,000.00"
    page.execute_script("window.letGo()")
    assert_selector "[role=row][data-row='#{gate.id}']"
    assert_no_selector "[role=row][data-row='#{@jobs.fence.id}']"
    assert_text "Rows have changed"
  end

  test "Find, a sort, Refresh and a change done in a task keep the undo history" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    edit "Roof", "Price", "99"
    assert_value @jobs.roof, @jobs.price, 99
    edit "Fence", "Price", "77"
    assert_value @jobs.fence, @jobs.price, 77
    edit "Roof", "Price", "55"
    assert_value @jobs.roof, @jobs.price, 55

    click_on "Find"
    find("input[aria-label='Find in this table']").fill_in with: "Roof"
    assert_selector ".grid-find__count", text: "1 match"
    assert_selector "[role=row][data-row]", count: 2 # Find hides no row (#101)
    send_keys :escape
    assert_no_selector ".grid-find__count"
    enter_grid
    send_keys [ :control, "z" ]
    assert_value @jobs.roof, @jobs.price, 99

    click_on "Sort"
    within("[role=dialog][aria-label=Sorts]") do
      click_on "Add a sort"
      select "Price", from: "Field"
      select "Descending", from: "Direction"
    end
    send_keys :escape
    # The sorted rows are here, so the only read left is the one Gate sets off.
    assert_selector "[role=columnheader][aria-sort=descending]"
    assert_selector "[role=row][data-filled=true]", count: 2
    # Another member's change to a sorted field offers Refresh.
    gate = Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gate").row
    assert_selector "[role=row][data-row='#{gate.id}']"
    Rows::Write.new(members(:owner)).update(gate, { @jobs.price.key => 5 })
    click_on "Refresh"
    enter_grid
    send_keys [ :control, "z" ]
    assert_value @jobs.fence, @jobs.price, 450.5

    # A clear past the inline limit runs as a task (202): Ctrl+Z straight
    # after it says it cannot be undone here, once, touching nothing; the
    # next press undoes what came before it.
    inline = Rows::Clear::INLINE
    Rows::Clear.send(:remove_const, :INLINE)
    Rows::Clear.const_set(:INLINE, 1)
    go_to "Roof", "Status"
    send_keys [ :shift, :down ], :delete
    assert_no_text "Clearing…"
    send_keys [ :control, "z" ]
    assert_text "That change was too large to undo here."
    assert_value @jobs.roof, @jobs.price, 99
    send_keys [ :control, "z" ]
    assert_text "Change undone."
    assert_value @jobs.roof, @jobs.price, 1200
  ensure
    if inline
      Rows::Clear.send(:remove_const, :INLINE)
      Rows::Clear.const_set(:INLINE, inline)
    end
  end

  test "undoing a paste that added rows moves them to the trash, and redo brings them back" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Fence", "Price"
    clipboard_event("paste", "10\n20\n30")
    assert_text "Added 2 rows."
    assert_selector "[role=row][data-row]", count: 4
    added = @jobs.table.live_rows.where.not(id: [ @jobs.roof.id, @jobs.fence.id ]).pluck(:id)
    assert_equal 2, added.size

    send_keys [ :control, "z" ]
    assert_text "Change undone."
    assert_selector "[role=row][data-row]", count: 2
    assert_value @jobs.fence, @jobs.price, 450.5
    assert_equal 2, @jobs.table.live_rows.count
    assert Page.where(id: added).all?(&:trashed_at)

    send_keys [ :control, :shift, "z" ]
    assert_text "Change redone."
    assert_selector "[role=row][data-row]", count: 4
    assert_value @jobs.fence, @jobs.price, 10
    assert_equal [ 20, 30 ], Page.where(id: added).order(:position).map { it.value(@jobs.price) }
    assert_equal 4, @jobs.table.live_rows.count
  end

  private

    # Keeps back the answer to every read of the rows until letGo: the rows as
    # they are now, or (ask_first: false) as they are once let go.
    def hold_answers(ask_first: true)
      page.execute_script(<<~JS, ask_first)
        const [ askFirst ] = arguments
        const ask = window.fetch
        const open = new Promise(resolve => { window.letGo = resolve })
        window.answered = false
        window.fetch = async (url, options) => {
          if (!String(url).includes("/rows.json")) return ask(url, options)
          const answer = askFirst && await ask(url, options)
          window.answered = true
          await open
          return answer || ask(url, options)
        }
      JS
    end

    # Keeps back the grid's short waits before it reads again until
    # letTimersGo, however slow the test is; asked counts them.
    def hold_short_timers
      page.execute_script(<<~JS)
        const [ set, clear, waiting ] = [ window.setTimeout, window.clearTimeout, new Map() ]
        window.asked = 0
        window.setTimeout = (action, wait, ...rest) => {
          if (wait !== 150) return set(action, wait, ...rest)
          waiting.set(`held ${++window.asked}`, action)
          return `held ${window.asked}`
        }
        window.clearTimeout = timer => waiting.delete(timer) || clear(timer)
        window.letTimersGo = () => {
          window.setTimeout = set
          waiting.forEach(action => action())
          waiting.clear()
        }
      JS
    end

    def wait_until(script)
      settled { page.evaluate_script(script) }
      assert page.evaluate_script(script), script
    end

    # Tab from the toolbar into the grid: the keyboard's way in.
    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=grid] :focus"
    end

    def column_of(name)
      find(:grid_header, name)["aria-colindex"]
    end

    # Moves the active cell with the arrow keys to a row and field.
    def go_to(title, field_name)
      target_line = find("[role=row][data-row='#{Page.rows.find_by!(parent: @jobs.table, title: title).id}']")["aria-rowindex"].to_i
      target_col = column_of(field_name).to_i
      cell = find("[role=grid] .grid-cell--active, [role=grid] .grid-head__cell--active")
      line, col = cell.find(:xpath, "..")["aria-rowindex"].to_i, cell["aria-colindex"].to_i
      send_keys(*([ line < target_line ? :down : :up ] * (target_line - line).abs))
      send_keys(*([ col < target_col ? :right : :left ] * (target_col - col).abs))
      assert_selector ".grid-cell--active[aria-colindex='#{target_col}']"
    end

    # Moves to a row's field, opens its editor, types, and presses Enter.
    def edit(title, field_name, text)
      go_to title, field_name
      send_keys :enter
      assert_selector ".grid-editor"
      find(".grid-editor input, .grid-editor textarea").send_keys([ SELECT_ALL, "a" ], :backspace)
      send_keys text, :enter
      assert_no_selector ".grid-editor"
    end

    def assert_value(row, field, expected)
      wait_for { Page.find(row.id).value(field) == expected }
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end

    # Fires a paste event on the focused cell, as Ctrl+V does.
    def clipboard_event(kind, text)
      page.execute_script(<<~JS, kind, text)
        const data = new DataTransfer()
        data.setData("text/plain", arguments[1])
        document.activeElement.dispatchEvent(new ClipboardEvent(arguments[0], { clipboardData: data, bubbles: true, cancelable: true }))
      JS
    end
end

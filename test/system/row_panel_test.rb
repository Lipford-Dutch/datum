require "application_system_test_case"

# A row's page beside the grid, a board and a calendar (grid/row_panel.js): what
# is in the panel is the row it was last asked for, whatever comes late.
class RowPanelTest < ApplicationSystemTestCase
  LAYOUTS = %w[grid board calendar].freeze

  setup do
    @jobs = create_jobs_table
    @day = add_field(@jobs.table, "Day", "date")
    @jobs.table.live_rows.each { |row| Rows::Write.new(members(:owner)).update(row, { @jobs.status.key => "Open", @day.key => "2026-11-10" }) }
    @deck = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Deck", @jobs.status.key => "Open", @day.key => "2026-11-10" }).row
    @rows = [ @jobs.roof, @jobs.fence, @deck ]
    sign_in_as members(:editor)
  end

  LAYOUTS.each do |layout|
    [ true, false ].each do |drawing|
      test "an earlier row's late answer leaves the row moved on to: #{layout}, #{"asked for while the first was drawn" if drawing}" do
        roof, fence, deck = in_order(layout)
        hold_answer_of fence
        page.execute_script("late.holdDrawing()") if drawing
        open_row layout, roof
        assert_row roof
        step
        settled { page.evaluate_script("late.asked") }
        page.execute_script("late.finishDrawing()")
        a_few_repaints
        step
        assert_row deck
        type_price "77"
        page.execute_script("late.answer()")
        settled { page.evaluate_script("late.answered") }
        assert_late_delivered fence
        a_few_repaints
        assert_row deck
        assert_field "Price", with: "77.00"
        assert_equal({ deck.id => 77 }, changed_prices)
      end
    end

    test "what is typed while the next row is on its way is saved in no row: #{layout}" do
      roof, fence, = in_order(layout)
      hold_answer_of fence
      open_row layout, roof
      assert_row roof
      step
      settled { page.evaluate_script("late.asked") }
      click_price
      page.driver.browser.action.send_keys("55", :tab).perform
      page.execute_script("late.answer()")
      assert_selector ".row-panel form#row_values[action='#{page_values_path(fence)}']"
      assert_empty changed_prices
      assert_row fence
      type_price "77"
      assert_equal({ fence.id => 77 }, changed_prices)
    end

    test "typing on after stepping away from a field does nothing: #{layout}" do
      roof, fence, deck = in_order(layout)
      hold_answer_of fence
      open_row layout, roof
      assert_row roof
      find(".row-panel [data-key='#{@jobs.price.key}'] input").click
      step
      settled { page.evaluate_script("late.asked") }
      page.driver.browser.action.send_keys("5 jk/?", :enter, :space).perform
      page.execute_script("late.answer()")
      assert_row fence
      page.driver.browser.action.send_keys("j/ ", :enter).perform
      a_few_repaints
      assert_row fence
      assert_no_selector "dialog[open]"
      assert_equal "row-panel-title", page.evaluate_script("document.activeElement.id")
      assert_empty changed_prices
      step
      assert_row deck
    end

    test "while the next row is on its way the one shown takes no input: #{layout}" do
      roof, fence, = in_order(layout)
      hold_answer_of fence
      open_row layout, roof
      assert_row roof
      find(".row-panel [data-key='#{@jobs.price.key}'] input").click
      step
      settled { page.evaluate_script("late.asked") }
      assert_selector ".row-panel[aria-busy=true]"
      assert_row roof
      click_price
      page.driver.browser.action.send_keys("55").perform
      page.execute_script("late.answer()")
      assert_row fence
      assert_no_selector ".row-panel[aria-busy]"
      type_price "77"
      assert_equal({ fence.id => 77 }, changed_prices)
    end

    test "stepping from a field announces only the opened row once, even after rapid steps: #{layout}" do
      roof, fence, deck = in_order(layout)
      hold_answer_of fence
      open_row layout, roof
      assert_row roof
      record_panel_announcements

      find(".row-panel [data-key='#{@jobs.price.key}'] input").click
      step
      settled { page.evaluate_script("late.asked") }
      assert_equal [], panel_announcements

      step
      assert_row deck
      page.execute_script("late.answer()")
      settled { page.evaluate_script("late.answered") }
      assert_late_delivered fence
      a_few_repaints
      assert_equal [ Page.find(deck.id).name ], panel_announcements
      assert_equal "row-panel-title", page.evaluate_script("document.activeElement.id")

      page.execute_script("window.panelAnnouncements.length = 0")
      page.execute_script("late.stop()")
      step_back
      assert_row fence
      assert_equal [ Page.find(fence.id).name ], panel_announcements
    end
  end

  test "stepping through unnamed rows announces each opened row once" do
    first = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "", @jobs.status.key => "Open", @day.key => "2026-11-10" }).row
    second = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "", @jobs.status.key => "Open", @day.key => "2026-11-10" }).row
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row='#{second.id}']"

    open_row "grid", @deck
    assert_row @deck
    record_panel_announcements

    find("button[aria-label='Next row']").click
    assert_row first
    assert_equal [ "Untitled" ], panel_announcements

    find("button[aria-label='Next row']").click
    assert_row second
    assert_equal [ "Untitled", "Untitled" ], panel_announcements
  end

  test "stepping to a row renamed before its page arrives announces the new name" do
    roof, fence, deck = in_order("grid")
    hold_answer_of fence
    open_row "grid", roof
    assert_row roof
    record_panel_announcements

    find(".row-panel [data-key='#{@jobs.price.key}'] input").click
    step
    settled { page.evaluate_script("late.asked") }
    Rows::Write.new(members(:owner)).update(fence, { @jobs.name.key => "Cedar fence" })
    page.execute_script("late.answer()")
    assert_row fence
    assert_equal [ "Cedar fence" ], panel_announcements

    page.execute_script("late.stop()")
    page.execute_script("window.panelAnnouncements.length = 0")
    hold_answer_of deck
    find("button[aria-label='Next row']").click
    settled { page.evaluate_script("late.asked") }
    Rows::Write.new(members(:owner)).update(deck, { @jobs.name.key => "Back deck" })
    page.execute_script("late.answer()")
    assert_row deck
    assert_equal [ "Back deck" ], panel_announcements
  end

  test "a row that cannot be read leaves the one shown, and says so" do
    roof, fence, deck = in_order("grid")
    open_row "grid", roof
    assert_row roof
    { "no connection" => "fail", "a page without the row" => "empty" }.each do |how, answer|
      hold_answer_of fence, answer
      step
      settled { page.evaluate_script("late.asked") }
      page.execute_script("late.answer()")
      assert_selector ".grid-footer__status", text: "The row could not be opened."
      assert_row roof
      assert_selector ".row-panel__pos", text: "1 of 3"
      page.execute_script("late.stop()")
    end
    type_price "78"
    assert_equal({ roof.id => 78 }, changed_prices)
    2.times do |n|
      step
      assert_row [ fence, deck ][n]
      assert_no_selector ".grid-footer__status", text: "could not be opened"
    end
  end

  private
    # The rows as each layout steps through them, the first one first.
    def in_order(layout)
      view = Views::Edit.new(members(:owner), @jobs.table).create({ "layout" => layout, "name" => "Another", "date_field" => (@day.key if layout == "calendar") }.compact).view
      visit page_view_path(@jobs.table, view, **(layout == "calendar" ? { month: "2026-11" } : {}))
      place = layout == "grid" ? "[role=row][data-row]" : "[data-row]"
      assert_selector place, minimum: 3
      ids = all(place).map { it["data-row"].to_i }.uniq
      @rows.sort_by { ids.index(it.id) }
    end

    def open_row(layout, row)
      if layout == "grid"
        find("[role=row][data-row='#{row.id}'] [aria-colindex='1']").click
        page.driver.browser.action.key_down(:control).send_keys(:enter).key_up(:control).perform
      else
        find("[data-row='#{row.id}']", match: :first).click
      end
    end

    def step = page.driver.browser.action.key_down(:alt).send_keys(:down).key_up(:alt).perform

    def step_back = page.driver.browser.action.key_down(:alt).send_keys(:up).key_up(:alt).perform

    def record_panel_announcements
      page.execute_script(<<~JS)
        const log = window.panelAnnouncements = []
        const panel = document.querySelector(".row-panel")
        panel.addEventListener("focusin", event => {
          if (event.target.matches(".row-panel__title")) log.push(event.target.textContent)
        })
        const observer = new MutationObserver(records => {
          for (const record of records) {
            const node = record.target.nodeType === Node.TEXT_NODE ? record.target.parentElement : record.target
            const text = node?.textContent?.trim()
            if (text) log.push(text)
          }
        })
        for (const region of panel.querySelectorAll(".row-panel__head [role='status'], .row-panel__head [aria-live]:not(.row-panel__pos)")) {
          observer.observe(region, { childList: true, characterData: true, subtree: true })
        }
      JS
    end

    def panel_announcements = page.evaluate_script("window.panelAnnouncements")

    # The panel's name, its link and its form are one row's.
    def assert_row(row)
      name = Page.find(row.id).name
      assert_selector ".row-panel form#row_values[action='#{page_values_path(row)}']:not([inert] *)" if page.has_no_selector?(".row-panel[aria-busy]", wait: 0)
      assert_selector ".row-panel form#row_values[action='#{page_values_path(row)}']", count: 1
      assert_selector ".row-panel__title", text: name, visible: :all
      assert_selector ".row-panel__head a[href='#{page_path(row)}']"
    end

    # A real click where the field is, whether or not it takes one.
    def click_price
      box = page.evaluate_script("(b => [ b.x + b.width / 2, b.y + b.height / 2 ])(document.querySelector(\".row-panel [data-key='#{@jobs.price.key}'] input\").getBoundingClientRect())")
      %w[mousePressed mouseReleased].each { page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: it, x: box[0], y: box[1], button: "left", clickCount: 1) }
    end

    def type_price(price)
      find(".row-panel [data-key='#{@jobs.price.key}'] input").set(price)
      page.driver.browser.action.send_keys(:tab).perform
      assert_selector ".row-panel [data-row-form-target=status]", text: "Saved"
    end

    def changed_prices
      ActiveRecord::Base.uncached { @rows.map { Page.find(it.id) }.to_h { [ it.id, it.value(@jobs.price).to_i ] } }.reject { |id, price| price == price_of(id) }
    end

    def price_of(id) = { @jobs.roof.id => 1200, @jobs.fence.id => 450, @deck.id => 0 }.fetch(id)

    def assert_late_delivered(row)
      assert_nil page.evaluate_script("late.error")
      assert_equal 200, page.evaluate_script("late.status")
      assert_equal [ false, page_values_path(row) ],
        page.evaluate_script("[ late.frame?.isConnected, late.frame?.querySelector('form#row_values')?.getAttribute('action') ]")
    end

    def a_few_repaints = page.evaluate_async_script("let n = 6; const next = () => --n ? requestAnimationFrame(next) : arguments[0](true); next()")

    # The page of one row waits for late.answer(), and on demand the drawing of
    # the panel waits for late.finishDrawing(): Turbo counts a frame as loaded
    # only two repaints after its content is in, and until then does not cancel
    # what is asked of it next.
    def hold_answer_of(row, answer = nil)
      page.execute_script(<<~JS, page_path(row), answer)
        const [ path, how ] = arguments
        const send = window.fetch, draw = window.requestAnimationFrame.bind(window)
        let held = null
        const late = window.late = { stop() { window.fetch = send } }
        const go = new Promise(resolve => { late.answer = resolve })
        window.requestAnimationFrame = done => held ? held.push(done) : draw(done)
        late.holdDrawing = () => new MutationObserver((changes, observer) => {
          if (!document.querySelector(".row-panel form#row_values")) return
          observer.disconnect()
          held = []
        }).observe(document.querySelector(".row-panel"), { childList: true, subtree: true })
        late.finishDrawing = () => {
          const waiting = held || []
          held = null
          waiting.forEach(done => draw(done))
        }
        window.fetch = async (input, options) => {
          const url = new URL(input.url || input, location.href)
          if (url.pathname !== path || (options?.method || "GET").toUpperCase() !== "GET") return send(input, options)
          const frame = Array.from(document.querySelectorAll(".row-panel turbo-frame")).find(f => f.src && new URL(f.src, location.href).pathname === path)
          late.frame = frame
          late.asked = true
          await go
          const settle = () => {
            const loaded = frame?.loaded?.catch(() => null) || Promise.resolve()
            loaded.finally(() => setTimeout(() => draw(() => draw(() => { late.answered = true })), 0))
          }
          try {
            if (how === "fail") throw new TypeError("Failed to fetch")
            // Read without the signal: an answer on its way comes even if nobody waits for it any more.
            const forward = { ...(options || {}) }
            delete forward.signal
            if (input instanceof Request && !forward.headers) forward.headers = input.headers
            const response = await send(url.href, forward)
            late.status = response.status
            if (how === "empty") {
              return Object.defineProperty(new Response("<html><body>Bad gateway</body></html>", { status: 502, headers: { "Content-Type": "text/html" } }), "url", { value: url.href })
            }
            const body = await response.text()
            return Object.defineProperty(new Response(body, { status: response.status, statusText: response.statusText, headers: response.headers }), "url", { value: response.url })
          } catch (error) {
            if (how !== "fail") late.error = error.message
            throw error
          } finally {
            settle()
          }
        }
      JS
    end
end

require "application_system_test_case"

# The second press of a double click, a double tap or an Enter pressed twice
# acts only on what the first one acted on (double_press.js, presses.js).
class DoublePressTest < ApplicationSystemTestCase
  # What is pressed, after making and opening what it is on. Each sends one
  # request, and the page is then drawn anew.
  PLACES = {
    "Add a page" => ->(t) { t.visit t.root_path; "button[aria-label='Add a page']" },
    "a page's Move to trash" => ->(t) { t.visit t.page_path(t.pages(:handbook)); t.menu("Page actions"); ".page-actions form[action='#{t.page_path(t.pages(:handbook))}'] button" },
    "Restore" => ->(t) { %i[handbook plans].each { t.pages(it).update!(trashed_at: Time.current) }; t.visit t.trash_path; ".list__item form[action$=restoration] button" },
    "Create a public link" => ->(t) { t.visit t.page_sharing_path(t.pages(:handbook)); "form[action$=public_link] button" },
    "Restrict to named members" => ->(t) { t.visit t.page_sharing_path(t.pages(:handbook)); "#main form[action$=sharing] button" },
    "a member's Remove" => ->(t) {
      Sharing.new(t.members(:owner), t.pages(:handbook)).tap { |sharing| sharing.restrict; %i[editor viewer].each { sharing.add(t.members(it), "view") } }
      t.visit t.page_sharing_path(t.pages(:handbook)); "button[aria-label^='Remove ']"
    },
    "an invite's Revoke" => ->(t) {
      2.times { |n| t.visit t.members_path; t.click_on "Create invite link"; t.assert_button "Revoke", count: n + 1 }
      "form[action^='/members/invites/'] button"
    },
    "a webhook's Switch off" => ->(t) {
      t.visit t.webhook_path(Webhook.create!(created_by: t.members(:owner), url: "https://example.com/hook"))
      "#main form:has(input[name=switch]) button"
    },
    "Duplicate this view" => ->(t) { t.visit t.page_path(t.create_jobs_table.table); t.find("summary", text: "View options").click; "[aria-label='Duplicate this view']" }
  }.freeze

  setup { sign_in_as members(:owner) }
  teardown { cdp "Emulation.setTouchEmulationEnabled", enabled: false }

  PLACES.each do |name, open|
    %i[mouse touch Enter].each do |kind|
      { "redrawn at once" => false, "redrawn late" => true }.each do |how, late|
        test "pressed twice it acts once: #{name}, #{kind}, #{how}" do
          selector = open.call(self)
          assert_selector selector
          spot = aim(selector, kind)
          watch(hold: late)
          before = kept
          press_in_time do
            press spot, kind
            settled { page.evaluate_script("late.holding ? late.answered === 1 && late.drawings.length > 0 : late.drawn === 1 && !document.documentElement.ariaBusy") }
            assert_equal 1, page.evaluate_script("late.answered")
            once = kept
            assert_operator (once - before).size + (before - once).size, :>, 0
            2.times { press spot, kind }
            page.execute_script("late.draw()")
            assert_page_drawn
            assert_equal 1, page.evaluate_script("late.sent"), "sent once"
            assert_equal once, kept
            assert_no_selector "dialog[open]", wait: 0
          end
        end
      end
    end
  end

  # Buttons that send by script (sends.js), after opening what they are on.
  SENDERS = {
    "the grid's Add a row" => ->(t) { t.visit t.page_path(t.jobs.table); t.assert_selector "[role=row][data-row]", count: 2; ".grid-footer__add" },
    "a board's Add a row" => ->(t) { t.visit t.page_view_path(t.jobs.table, t.a_view("board")); "button[aria-label='Add a row to Open']" },
    "a calendar's Add a row on this day" => ->(t) {
      day = t.add_field(t.jobs.table, "Day", "date")
      Rows::Write.new(t.members(:owner)).update(t.jobs.roof, { day.key => "2026-11-10" })
      t.visit t.page_view_path(t.jobs.table, t.a_view("calendar", "date_field" => day.key), month: "2026-11")
      t.find("[data-day='2026-11-10'] .calendar-entry")
      t.find("[data-day='2026-11-10']").send_keys(:enter)
      ".popup button[data-sends]"
    },
    "Add field in the grid" => ->(t) {
      t.visit t.page_path(t.jobs.table)
      t.find(".grid-head__add").click
      t.find(".popup input[aria-label=Name]").set("Extra")
      ".popup button[type=submit]"
    },
    "Add a row on a phone" => ->(t) { t.viewport(390, 844); t.visit t.page_path(t.jobs.table); t.assert_text "Roof"; "button[data-sends]" }
  }.freeze

  SENDERS.each do |name, open|
    %i[mouse touch Enter].each do |kind|
      { "before the answer" => true, "just after the answer" => false }.each do |how, early|
        test "pressed twice it sends once: #{name}, #{kind}, #{how}" do
          selector = open.call(self)
          assert_selector selector
          spot = aim(selector, kind)
          hold_answers
          press_in_time do
            press spot, kind
            assert_equal 1, page.evaluate_script("late.sent")
            2.times { press spot, kind } if early
            page.execute_script("late.answer()")
            settled { page.evaluate_script("late.answered === 1") }
            2.times { press spot, kind } unless early
            assert_equal 1, page.evaluate_script("late.sent"), "sent once"
            assert_equal 1, made
          end
        end
      end
    end
  end

  test "a button that sends by script takes no press while it waits, and the next one half a second after" do
    spot = open_grid
    press_in_time do
      press spot, :mouse
      page.execute_script("window.at += 5000")
      press spot, :mouse
      assert_equal 1, page.evaluate_script("late.sent")
      page.execute_script("late.answer()")
      assert_selector "[role=row][data-row]", count: 3
      page.execute_script("window.at += 5000")
      press spot, :mouse
      settled { page.evaluate_script("late.answered === 2") }
      assert_equal 2, made
    end
  end

  # The calendar's button goes with its panel when it is pressed.
  SENDERS.except("a calendar's Add a row on this day").each do |name, open|
    test "a button never answered takes presses again when the page gives up, and a late answer makes nothing more: #{name}" do
      selector = open.call(self)
      assert_selector selector
      spot = aim(selector, :mouse)
      hold_answers
      time_is_up = five_seconds_on_demand
      press_in_time do
        press spot, :mouse
        page.execute_script("window.at += 4000")
        press spot, :mouse
        assert_equal 1, page.evaluate_script("late.sent")
        time_is_up.call
        assert_text "The new row is taking too long." if name == "the grid's Add a row"
        page.execute_script("window.at += 1000")
        spot = aim(selector, :mouse)
        press spot, :mouse
        settled { page.evaluate_script("late.sent === 2") }
        assert_equal 2, page.evaluate_script("late.sent")
        assert_equal "waiting", page.evaluate_script("document.querySelector(arguments[0]).dataset.sends", selector)
        settled { page.evaluate_script("late.arrived === 2") }
        both = kept
        page.execute_script("late.answer()")
        settled { page.evaluate_script("late.answered === 2") }
        assert_equal both, kept, "a late answer made something more"
        assert_equal name == "Add field in the grid" ? 1 : 2, made # a second field of that name is refused
      end
    end
  end

  test "what was refused can be sent again at once" do
    spot = open_grid
    press_in_time do
      press spot, :mouse
      page.execute_script("late.answer(422)")
      assert_text "Not added:"
      press spot, :mouse
      assert_equal 2, page.evaluate_script("late.sent")
      page.execute_script("late.answer()")
      assert_selector "[role=row][data-row]", count: 4 # the page refused the first answer, not the server
    end
  end

  test "Enter held down on Add a row adds one row, and Shift+Enter goes on adding" do
    open_grid(:Enter)
    enter = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }
    5.times { |n| cdp "Input.dispatchKeyEvent", type: "keyDown", text: "\r", autoRepeat: n > 0, **enter }
    cdp "Input.dispatchKeyEvent", type: "keyUp", **enter
    page.execute_script("late.answer()")
    assert_selector ".grid-editor"
    assert_equal 1, made
    keys = page.driver.browser.action # to what has the focus by then
    keys.send_keys(:escape).perform
    3.times { |n| keys.key_down(:shift).send_keys(:enter).key_up(:shift).perform; settled { @jobs.table.live_rows.count == 4 + n } }
    assert_equal 4, made
  end

  test "in a grid Enter opens a cell and goes on to the next as fast as it is pressed" do
    open_grid
    page.execute_script("late.answer()")
    find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='2']").click
    press_in_time do
      press nil, :Enter
      assert_selector ".grid-editor", wait: 0
      press nil, :Enter
      assert_no_selector ".grid-editor", wait: 0
      press nil, :Enter
      assert_selector ".grid-editor", wait: 0
    end
  end

  # A choice, several choices, linked rows and files: each has something
  # there that Enter would change or open.
  %w[Status Tags Rooms Files].each do |name|
    test "Enter pressed twice on a cell of #{name} opens its editor and changes nothing in it" do
      rooms = create_jobs_table(title: "Rooms", names: %w[Hall Attic])
      tags = add_field(jobs.table, "Tags", "multi_select", { choices: %w[Red Blue] })
      link = add_field(jobs.table, "Rooms", "link", { "table" => rooms.table.id })
      files = add_field(jobs.table, "Files", "attachment")
      write = Rows::Write.new(members(:owner))
      file = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")
      result = write.update(jobs.roof, { tags.key => %w[Red], link.key => [ rooms.roof.id ], files.key => [ file ] })
      assert result.ok?, result.inspect
      visit page_path(jobs.table)
      column = find(:grid_header, name)["aria-colindex"]
      find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='#{column}']").click
      before = kept
      page.execute_script("window.clicks = 0; window.addEventListener('click', () => window.clicks++)")
      press_in_time do
        press nil, :Enter
        assert_selector ".grid-editor", wait: 0
        2.times { press nil, :Enter }
        assert_selector ".grid-editor", wait: 0
        assert_equal 0, page.evaluate_script("clicks"), "opened a file"
        assert_equal before, kept
        next unless name == "Status"

        page.execute_script("window.at += 1000")
        press nil, :Enter # and now it picks
        assert_no_selector ".grid-editor"
      end
    end
  end

  # What is pressed again is the same thing: it takes every press.
  test "a menu's button opens and closes it with each press" do
    visit page_path(pages(:handbook))
    spot = aim("summary[aria-label='Page actions']", :mouse)
    press_in_time do
      3.times do |n|
        press spot, :mouse
        assert_equal n.even?, page.evaluate_script("document.querySelector(\"summary[aria-label='Page actions']\").parentElement.open")
      end
    end
  end

  test "a double click on a cell still edits it" do
    jobs = create_jobs_table
    visit page_path(jobs.table)
    assert_selector "[data-live=connected]"
    spot = aim("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='2']", :mouse)
    press_in_time { 2.times { |n| press spot, :mouse, count: n + 1 } }
    assert_selector ".grid-editor"
  end

  test "Enter pressed twice on a button that asks answers nothing" do
    visit members_path
    aim("form[action$=deactivation] button.button--danger", :Enter)
    press_in_time { 3.times { press nil, :Enter } }
    assert_selector "dialog.dialog--confirm[open]"
    a_moment_later
    press nil, :Enter
    assert_no_selector "dialog.dialog--confirm"
  end

  test "a page loaded in full takes no press until half a second after the last one" do
    visit root_path
    { 0 => true, 86_400_000 => false, -60_000 => false }.each do |ago, waits|
      page.execute_script("sessionStorage.setItem('datum:pressed', Date.now() - arguments[0])", ago)
      script = cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
        window.heard = []
        const set = window.setTimeout
        window.setTimeout = (run, ...rest) => String(run).includes("data-answered") ? (window.endTheWait = run, -1) : set(run, ...rest)
      JS
      page.driver.browser.navigate.refresh
      cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"]
      assert_equal waits, page.has_selector?("html[data-answered]", wait: 0), "#{ago} ms after"
      page.execute_script("document.addEventListener('click', () => heard.push('click'), true)")
      press [ 700, 500 ], :mouse
      assert_equal waits ? [] : %w[click], page.evaluate_script("heard")
      next unless waits

      page.execute_script("endTheWait()")
      a_moment_later
      press [ 700, 500 ], :mouse
      assert_equal %w[click], page.evaluate_script("heard")
    end
  end

  def jobs = @jobs ||= create_jobs_table

  def a_view(layout, more = {}) = Views::Edit.new(members(:owner), jobs.table).create({ "layout" => layout, "name" => "Another" }.merge(more)).view

  def menu(name) = find("summary[aria-label='#{name}']").click

  private
    def open_grid(kind = :mouse)
      visit page_path(jobs.table)
      assert_selector "[role=row][data-row]", count: 2
      aim(".grid-footer__add", kind).tap { hold_answers }
    end

    # The rows and fields made since create_jobs_table.
    def made = ActiveRecord::Base.uncached { jobs.table.live_rows.count - 2 + jobs.table.fields.where(name: "Extra").count }

    # What the grid's scripts send to make something is counted, and what it is
    # answered waits for late.answer(), which can say it was refused.
    def hold_answers
      page.execute_script(<<~JS)
        window.late = { sent: 0, arrived: 0, answered: 0, answer(status) { this.status = status; this.go() } }
        const go = new Promise(resolve => { late.go = resolve })
        const real = window.fetch
        window.fetch = async (url, options = {}) => {
          if (options.method !== "POST") return real(url, options)
          late.sent++
          const response = await real(url, options)
          late.arrived++
          await go
          late.answered++
          const { status } = late
          late.status = null
          return status ? new Response("{}", { status }) : response
        }
      JS
    end

    # Ends every wait of five seconds when called, instead of after them.
    def five_seconds_on_demand
      page.execute_script(<<~JS)
        const set = window.setTimeout, waits = []
        window.setTimeout = (run, ms, ...rest) => ms === 5000 ? (waits.push(run), -1) : set(run, ms, ...rest)
        window.endWaits = () => waits.splice(0).forEach(run => run())
      JS
      -> { page.execute_script("endWaits()") }
    end

    # Where it is, scrolled into view and, for a key, with the focus.
    def aim(selector, kind)
      cdp "Emulation.setTouchEmulationEnabled", enabled: kind == :touch
      page.evaluate_script(<<~JS, selector, kind.to_s)
        (() => {
          const control = window.pressedFirst = document.querySelector(arguments[0])
          control.scrollIntoView({ block: "center", behavior: "instant" })
          if (arguments[1] === "Enter") control.focus()
          const box = control.getBoundingClientRect()
          return [ Math.round(box.x + box.width / 2), Math.round(box.y + box.height / 2) ]
        })()
      JS
    end

    # Counts the forms sent and answered. hold: what they answer waits to be
    # drawn until late.draw(), however fast the computer is.
    def watch(hold:)
      page.execute_script(<<~JS, hold)
        window.late = { sent: 0, answered: 0, drawn: 0, holding: arguments[0], drawings: [], draw() { this.holding = false; this.drawings.forEach(go => go()) } }
        document.addEventListener("turbo:submit-start", () => late.sent++)
        document.addEventListener("turbo:submit-end", () => late.answered++)
        document.addEventListener("turbo:render", () => late.drawn++)
        document.addEventListener("turbo:before-render", event => {
          if (!late.holding) return
          event.preventDefault()
          late.drawings.push(event.detail.resume)
        })
      JS
    end

    def assert_page_drawn
      settled { page.evaluate_script("late.drawn > 0 && !document.documentElement.ariaBusy") }
      assert_operator page.evaluate_script("late.drawn"), :>, 0
    end

    # Every row the presses can have made or changed.
    def kept
      ActiveRecord::Base.uncached { [ Page, View, Field, Share, Invite, Webhook, Comment, Member, Link, ActiveStorage::Attachment ].flat_map { |model| model.order(:id).map { [ model.name, it.attributes ] } } }
    end

    # The presses in the block come a quarter of a second after one another by
    # the page's own clock, however slow the computer is.
    def press_in_time
      a_moment_later
      page.execute_script(<<~JS)
        window.at = performance.now() + window.eventsAhead
        for (const type of [ "pointerdown", "keydown" ]) window.addEventListener(type, () => { window.at += 250 }, true)
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return window.at } })
      JS
      yield
    end

    def press(spot, kind, count: 1)
      if kind == :Enter
        enter = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }
        cdp "Input.dispatchKeyEvent", type: "keyDown", text: "\r", **enter
        cdp "Input.dispatchKeyEvent", type: "keyUp", **enter
      elsif kind == :touch
        cdp "Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ { x: spot[0], y: spot[1] } ]
        cdp "Input.dispatchTouchEvent", type: "touchEnd", touchPoints: []
      else
        %w[mousePressed mouseReleased].each { cdp "Input.dispatchMouseEvent", type: it, x: spot[0], y: spot[1], button: "left", clickCount: count }
      end
    end

    def cdp(command, **options) = page.driver.browser.execute_cdp(command, **options)
end

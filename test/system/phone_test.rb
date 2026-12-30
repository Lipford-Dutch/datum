require "application_system_test_case"
require_relative "../test_helpers/phone_test_helper"
require_relative "../test_helpers/layout_test_helper"

# M14: datum on a phone. Every main screen keeps the phone rules at a small
# and a large phone's size, portrait and landscape; then the journeys a
# phone is for: the sidebar, a table as a list of rows, a row's fields
# changed and a comment, a row added, a card moved without dragging, the
# calendar's month strip and a form sent.
class PhoneTest < ApplicationSystemTestCase
  include PhoneTestHelper
  include LayoutTestHelper

  setup do
    @jobs = create_jobs_table
    @board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Job requests").view
  end

  teardown { desktop_size }

  test "every main screen fits a phone: no sideways scroll, 16px inputs, 44px tap targets, named controls, headings in order" do
    due = add_field(@jobs.table, "Due", "date")
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "By date", "date_field" => due.key).view
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 5.times.map { { @jobs.name.key => "Visit #{it}", due.key => Date.current.to_s } })
    Member.add_agent(owner: members(:owner), name: "Sync bot", role: "editor")
    webhook = create_webhook("http://127.0.0.1:9/hook")
    invite = Invite.create!(role: "editor", created_by: members(:owner), expires_at: 1.day.from_now)
    rule = create_rule(@jobs.table, trigger: "created", action: "set_field", set_field: @jobs.status.key, set_value: "Done") # M12
    Rules::Edit.new(members(:owner), @jobs.table).run_now(rule, @jobs.roof)

    visit new_session_path
    assert_phone_ready "sign in", ready: "h1"
    visit join_path(token: invite.token)
    assert_phone_ready "join", ready: "h1"

    sign_in_as members(:owner)
    {
      "home" => [ root_path, "h1" ],
      "a page" => [ page_path(pages(:handbook)), ".body-head" ],
      "a table, as a list of rows" => [ page_path(@jobs.table), ".row-card" ],
      "a row" => [ page_path(@jobs.roof), "#row_values" ],
      "a board" => [ page_view_path(@jobs.table, @board), ".card" ],
      "a calendar" => [ page_view_path(@jobs.table, calendar), ".calendar-strip" ],
      "a calendar's week" => [ page_view_path(@jobs.table, calendar, week: Date.current.beginning_of_week(:sunday).to_s), ".calendar-list .calendar-entry" ],
      "a form" => [ page_view_path(@jobs.table, @form), ".form-card" ],
      "the share panel" => [ page_sharing_path(pages(:handbook)), "h1" ],
      "notifications" => [ notifications_path, "h1" ],
      "account" => [ account_path, "h1" ],
      "members" => [ members_path, "h1" ],
      "workspace" => [ workspace_path, "h1" ],
      "agents" => [ account_agents_path, "h1" ],
      "webhooks" => [ webhooks_path, "h1" ],
      "a webhook and its deliveries" => [ webhook_path(webhook), "h1" ],
      "the rules" => [ page_rules_path(@jobs.table), "h1" ],
      "a rule and its runs" => [ page_rule_path(@jobs.table, rule), ".rule-run" ],
      "the trash" => [ trash_path, "h1" ]
    }.each do |name, (path, ready)|
      desktop_size
      visit path
      assert_phone_ready name, ready: ready
    end

    # Installable: the service worker is registered and answers for the app.
    assert page.evaluate_async_script(<<~JS), "the service worker is not registered"
      const done = arguments[arguments.length - 1]
      navigator.serviceWorker.ready.then(registration => done(Boolean(registration.active)))
    JS
  end

  test "the sidebar opened before its pages have come takes the focus, and gives it to the first control when they do" do
    sign_in_as members(:editor)
    phone_size
    holding_the_tree do |answer|
      visit page_path(pages(:handbook))
      click_on "Show pages"
      assert_selector "#sidebar", text: "Loading pages"
      assert_equal "sidebar", page.evaluate_script("document.activeElement.id")
      answer.call
      assert_selector "#sidebar [role=treeitem]", text: "Projects"
      assert_selector "#sidebar button:focus", count: 1
    end
  end

  test "the sidebar is behind a button: it holds the focus and closes on Escape, on the back gesture and on choosing a page" do
    sign_in_as members(:editor)
    phone_size
    visit page_path(pages(:handbook))
    assert_no_selector "#sidebar"

    click_on "Show pages"
    assert_selector "#sidebar [role=treeitem]", text: "Projects"
    assert page.evaluate_script("document.getElementById('sidebar').contains(document.activeElement)"), "focus is not in the sidebar"
    assert page.evaluate_script("document.getElementById('main').inert"), "the page behind the sidebar can still take focus"
    10.times do
      send_keys :tab
      inside = page.evaluate_script("document.getElementById('sidebar').contains(document.activeElement) || document.activeElement.matches('.sidebar-toggle')")
      assert inside, "Tab left the open sidebar"
    end
    send_keys :escape
    assert_no_selector "#sidebar"
    assert_equal "Show pages", page.evaluate_script("document.activeElement.getAttribute('aria-label')")

    click_on "Show pages"
    assert_selector "#sidebar [role=treeitem]", text: "Projects"
    page.go_back
    assert_no_selector "#sidebar"
    assert_current_path page_path(pages(:handbook))
    assert_field "Title", with: "Handbook"

    click_on "Show pages"
    assert_selector "#sidebar [role=treeitem]", text: "Projects"
    page.driver.browser.action.move_to_location(340, 400).click.perform # beside the sidebar
    assert_no_selector "#sidebar"
    assert_current_path page_path(pages(:handbook))

    click_on "Show pages"
    within("#sidebar") { click_on "Projects" }
    assert_field "Title", with: "Projects"
    assert_no_selector "#sidebar"
    assert_current_path page_path(pages(:projects))
    # The sidebar's history entry was replaced, not left behind: one step back is the page before.
    page.go_back
    assert_current_path page_path(pages(:handbook))
    page.go_back
    assert_current_path root_path
  end

  test "a table on a phone is a list of rows: open one, change its fields and comment, add a row; building is left to a larger screen" do
    sign_in_as members(:editor)
    phone_size
    visit page_path(@jobs.table)
    assert_selector ".row-card", text: "Roof"
    assert_no_selector "[role=grid]"
    frame, list = page.evaluate_script("[ '.grid-frame', '.row-list' ].map(selector => Math.round(document.querySelector(selector).getBoundingClientRect().width))")
    assert_in_delta frame, list, 1, "the list of rows is as wide as its frame: the grid it replaces takes no room (#92)"
    assert_text "Adding and changing fields, formulas and views needs a larger screen."
    assert_no_button "Add a view"
    assert_no_selector "#fields"
    within(".row-card", text: "Roof") { assert_text "Price: $1,200.00" }

    click_on "Filter"
    assert_selector ".popup--sheet[role=dialog]", text: "Filters"
    send_keys :escape
    assert_no_selector ".popup--sheet"

    find(".row-card", text: "Roof").click
    assert_current_path page_path(@jobs.roof)
    assert_equal "text", find_field("Price")["inputmode"] # a sign can be typed: iOS's decimal keypad has none
    fill_in "Price", with: "1300"
    select "Done", from: "Status"
    assert_selector ".save-status", text: /\ASaved\z/
    assert_equal BigDecimal("1300"), @jobs.roof.reload.values[@jobs.price.key].to_d
    assert_equal @jobs.done, @jobs.roof.values[@jobs.status.key]
    assert_equal 1, Change.where(page: @jobs.roof, member: members(:editor), field_key: @jobs.price.key).count

    comment = rich_text_editor(".comment-form")
    comment.click
    comment.send_keys("Price agreed")
    click_on "Comment"
    assert_selector "#activity .comment__body", text: "Price agreed"

    page.go_back
    assert_selector ".row-card", text: "Roof"
    within(".row-card", text: "Roof") { assert_text "Price: $1,300.00" }
    click_on "Add a row"
    assert_selector "#row_values"
    added = Page.rows.where(parent_id: @jobs.table.id).order(:id).last
    assert_current_path page_path(added)
  end

  test "a link field on a row's page: search the other table and pick, in a sheet on a phone" do
    customers = Page.add_table(created_by: members(:owner), title: "Customers")
    title = customers.fields.reload.first
    Rows::Write.new(members(:owner)).create_rows(customers, [ "Acme Builders", "Baker Homes", "Cole Roofing" ].map { { title.key => it } })
    customer = add_field(@jobs.table, "Customer", "link", { "table" => customers.id, "many" => false })
    sign_in_as members(:editor)
    phone_size
    visit page_path(@jobs.roof)
    click_on "Choose rows of Customers"
    within(".popup--sheet[role=dialog]") do
      fill_in "Search rows of Customers by title", with: "bak"
      assert_no_button "Acme Builders"
      click_on "Baker Homes"
    end
    assert_selector ".save-status", text: /\ASaved\z/
    assert_checked_field "Baker Homes"
    linked = Page.find(@jobs.roof.reload.values[customer.key].first)
    assert_equal "Baker Homes", linked.title
  end

  test "each field of a row's page saves on its own: a refused value is said beside its field and kept, and the rest are saved" do
    photos = add_field(@jobs.table, "Photos", "attachment")
    sign_in_as members(:editor)
    phone_size
    visit page_path(@jobs.roof)
    assert_no_button "Save"
    fill_in "Price", with: "lots\t"
    assert_selector ".form-card__problem", text: /Price/
    assert_equal "true", find_field("Price")["aria-invalid"]
    select "Done", from: "Status"
    attach_file "Add files", Rails.root.join("public/icon.png")
    assert_checked_field "Keep icon.png"
    assert_selector ".save-status--problem", text: "Not saved: Price"
    assert_field "Price", with: "lots"
    assert_select "Status", selected: "Done"
    @jobs.roof.reload
    assert_equal [ 1200, @jobs.done ], [ @jobs.roof.values[@jobs.price.key].to_d, @jobs.roof.values[@jobs.status.key] ]
    assert_equal [ "icon.png" ], photos.value_type.blobs(@jobs.roof.values[photos.key]).map { it.filename.to_s }

    fill_in "Price", with: "1250\t"
    assert_selector ".save-status", text: /\ASaved\z/
    assert_no_selector ".form-card__problem"
    assert_equal 1250, @jobs.roof.reload.values[@jobs.price.key].to_d
  end

  test "a filter of the member's own that hides every row says so on the list and offers Reset, a 44px tap target" do
    sign_in_as members(:viewer)
    phone_size
    visit page_path(@jobs.table)
    assert_selector ".row-card", count: 2
    click_on "Filter"
    within(".popup--sheet[role=dialog]") do
      click_on "Add a filter"
      select "Price", from: "Field"
      select ">", from: "Operator"
      fill_in "Value", with: "5000"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_no_selector ".row-card"
    within(".row-list__empty") do
      assert_text "No rows match this view's filters."
      assert_operator find_button("Reset").evaluate_script("this.getBoundingClientRect().height"), :>=, 44
      click_on "Reset"
    end
    assert_selector ".row-card", count: 2
    assert_no_text "No rows match this view's filters."
  end

  test "the list of rows keeps its place: open a row far down and come back to it" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 600.times.map { { @jobs.name.key => format("Row %03d", it) } })
    sign_in_as members(:editor)
    phone_size
    visit page_path(@jobs.table)
    assert_selector ".row-card", text: "Roof"
    page.execute_script("document.querySelector('.row-list').scrollTop = 502 * 96")
    card = find(".row-card", text: "Row 500")
    top = page.evaluate_script("document.querySelector('.row-list').scrollTop")
    card.click
    assert_current_path page_path(Page.rows.find_by!(parent: @jobs.table, title: "Row 500"))
    page.go_back
    assert_selector ".row-card", text: "Row 500"
    assert_in_delta top, page.evaluate_script("document.querySelector('.row-list').scrollTop"), 2
  end

  test "turning a tablet into a phone's width never drops what was typed: a cell edit is saved, a refused one keeps the grid, a row open beside it is saved" do
    sign_in_as members(:editor)
    viewport(1180, 820)
    visit page_path(@jobs.table)
    price = ->(row) { find("[role=row][data-row='#{row.id}'] [aria-colindex='2']") }

    price.(@jobs.roof).double_click
    find(".grid-editor input").send_keys([ SELECT_ALL, "a" ], :backspace, "1500")
    viewport(820, 1180)
    assert_selector ".row-card", text: "Roof"
    wait_for { @jobs.roof.reload.values[@jobs.price.key].to_d == 1500 }

    viewport(1180, 820)
    price.(@jobs.fence).double_click
    find(".grid-editor input").send_keys([ SELECT_ALL, "a" ], :backspace, "lots")
    viewport(820, 1180)
    assert_selector ".grid-editor__problem, .grid-problem"
    assert_selector "[role=grid]"
    assert_no_selector ".row-card"
    send_keys :escape

    viewport(1180, 820)
    find("[role=row][data-row='#{@jobs.fence.id}']").hover
    click_on "Open Fence"
    within(".row-panel") { fill_in "Price", with: "999" }
    viewport(820, 1180)
    assert_current_path page_path(@jobs.fence)
    assert_field "Price", with: "999.00"
    assert_equal 999, @jobs.fence.reload.values[@jobs.price.key].to_d
  end

  test "a board on a phone shows one column at a time, steps between them, and moves a card by its menu" do
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-steps__label", text: "Open · 1 of 4"
    click_on "Next column"
    assert_selector ".board-steps__label", text: "Done · 2 of 4"
    click_on "Previous column"
    assert_selector ".board-steps__label", text: "Open · 1 of 4"

    find(".card[data-row='#{@jobs.roof.id}'] .card__menu").click
    within(".popup--sheet[role=menu]") { click_on "Move to Done" }
    wait_for { @jobs.roof.reload.values[@jobs.status.key] == @jobs.done }
    click_on "Next column"
    within(".board-column[data-column='#{@jobs.done}']") { assert_selector ".card", text: "Roof" }

    find(".card[data-row='#{@jobs.roof.id}']").click
    assert_current_path page_path(@jobs.roof)
  end

  test "a board column with more cards than fit scrolls, and each card stays as tall as what it shows" do
    write = Rows::Write.new(members(:owner))
    12.times { |i| write.create(@jobs.table, { @jobs.name.key => "Order #{i}", @jobs.price.key => "#{i}00", @jobs.status.key => "Open" }) }
    Views::Edit.new(members(:owner), @jobs.table).update(@board, "card_fields" => [ @jobs.price.key, @jobs.status.key ])
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-column[data-column='#{@jobs.open}'] .card", count: 13
    cards = evaluate_script("[...document.querySelectorAll('.board-column__cards')[0].children].map(c => [c.getBoundingClientRect().height, c.scrollHeight])")
    assert cards.all? { |height, content| height >= content }, "cards shorter than their content: #{cards.inspect}"
  end

  test "the calendar on a phone is a list by day under the month as a strip; a busy day shows a few rows, and later days load as it scrolls" do
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-03" })
    # A row on each day from the 4th to the 9th puts the marker for later days
    # some 600px below a phone's screen, so they are not read until the list
    # is scrolled, whatever the platform's fonts (M15: on macOS it was near
    # the fold).
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, (4..9).map { { @jobs.name.key => "Early #{it}", due.key => "2026-11-0#{it}" } } +
      520.times.map { { @jobs.name.key => "Busy #{it}", due.key => "2026-11-10" } } + [ { @jobs.name.key => "Late job", due.key => "2026-11-25" } ])
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "By date", "date_field" => due.key).view
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, calendar, month: "2026-11")

    # The first 500 rows: the 3rd to the 9th whole, the 10th not yet, the 25th not read.
    assert_selector "#calendar-day-2026-11-10"
    within(:xpath, "//h3[@id='calendar-day-2026-11-10']/following-sibling::ul[1]") do
      assert_selector ".calendar-entry", count: 3
      assert_button "More rows on this day"
    end
    assert_no_selector "#calendar-day-2026-11-25"
    assert_operator all(".calendar-list .calendar-entry").size, :<=, 10 # one each on the 3rd to the 9th, and 3 on the 10th

    strip_day = find(".calendar-strip button", text: /\A3\z/)
    assert_match(/1 row\z/, strip_day["aria-label"])
    strip_day.click
    assert_equal "calendar-day-2026-11-03", page.evaluate_script("document.activeElement.closest('h3').id")

    # Scrolling brings the later days. Going to the 3rd can already have
    # scrolled the marker for them into view, and they may have come (and the
    # marker gone) by now (M15: on macOS they had): scroll to it if it is
    # still there; either way the 25th, absent above, must come.
    page.execute_script("document.querySelector('.calendar-list__later')?.scrollIntoView({ block: 'center' })")
    assert_selector "#calendar-day-2026-11-25"
    within(:xpath, "//h3[@id='calendar-day-2026-11-10']/following-sibling::ul[1]") do
      assert_selector ".calendar-entry", count: 3
      find(".calendar-list__more", text: "+517 more").click
    end
    within(".popup--sheet") do
      assert_selector ".calendar-day-list [data-row]", count: 50
      assert_button "Show more (470)"
    end
    assert_empty phone_problems
  end

  test "a touch screen in landscape gets the grid; nothing there needs hover: the open control shows and an error says why on a second tap" do
    add_field(@jobs.table, "Per day", "formula", { "formula" => "{Price} / 0" })
    sign_in_as members(:editor)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
    viewport(1024, 768)
    visit page_path(@jobs.table)
    assert_selector "[role=grid] [role=gridcell]", text: "Roof"
    assert_no_selector ".row-card"
    assert_equal "1", page.evaluate_script("getComputedStyle(document.querySelector('.grid-open')).opacity")

    error = find("[role=row][data-row='#{@jobs.roof.id}'] .grid-cell__error").find(:xpath, "..")
    error.click
    error.click
    assert_selector ".grid-problem", text: "Per day: Cannot divide by zero."
  ensure
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  end

  test "a public form at 360px: the right keyboard for each field, filled with a thumb and sent" do
    add_field(@jobs.table, "Email", "email")
    add_field(@jobs.table, "Phone", "phone")
    token = Views::Edit.new(members(:owner), @jobs.table).switch_on_form_link(@form)
    phone_size
    visit public_form_path(token: token)
    assert_equal [ "email", "email" ], [ find_field("Email")["type"], find_field("Email")["autocomplete"] ]
    assert_equal [ "tel", "tel" ], [ find_field("Phone")["type"], find_field("Phone")["autocomplete"] ]
    assert_equal "text", find_field("Price")["inputmode"] # a sign can be typed: iOS's decimal keypad has none
    assert_empty phone_problems

    fill_in "Name", with: "Gutters"
    fill_in "Price", with: "80"
    fill_in "Email", with: "sam@example.com"
    click_on "Send"
    assert_selector ".form-card__sent"
    assert Page.rows.where(parent_id: @jobs.table.id, title: "Gutters").exists?
  end

  private
    # The tree's answer waits until it is called for: the tests' server runs in this process.
    def holding_the_tree
      real, gate = Pages::TreesController.instance_method(:show), Queue.new
      Pages::TreesController.define_method(:show) { gate.pop; real.bind_call(self) }
      yield -> { gate.close }
    ensure
      gate.close
      Pages::TreesController.define_method(:show, real)
    end
end

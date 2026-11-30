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
    invite = Invite.create!(role: "editor", created_by: members(:owner), expires_at: 1.day.from_now)

    visit new_session_path
    assert_phone_ready "sign in", ready: "h1"
    visit join_path(token: invite.token)
    assert_phone_ready "join", ready: "h1"

    sign_in_as members(:owner)
    {
      "home" => [ root_path, "h1" ],
      "a page" => [ page_path(pages(:handbook)), "lexxy-editor" ],
      "a table, as a list of rows" => [ page_path(@jobs.table), ".row-card" ],
      "a row" => [ page_path(@jobs.roof), "#row_values" ],
      "a board" => [ page_view_path(@jobs.table, @board), ".card" ],
      "a calendar" => [ page_view_path(@jobs.table, calendar), ".calendar-strip" ],
      "a form" => [ page_view_path(@jobs.table, @form), ".form-card" ],
      "the share panel" => [ page_sharing_path(pages(:handbook)), "h1" ],
      "notifications" => [ notifications_path, "h1" ],
      "account" => [ account_path, "h1" ],
      "members" => [ members_path, "h1" ],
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
    assert_equal "decimal", find_field("Price")["inputmode"]
    fill_in "Price", with: "1300"
    select "Done", from: "Status"
    click_on "Save"
    assert_text "Saved."
    assert_equal BigDecimal("1300"), @jobs.roof.reload.values[@jobs.price.key].to_d
    assert_equal @jobs.done, @jobs.roof.values[@jobs.status.key]
    assert_equal 1, Change.where(page: @jobs.roof, member: members(:editor), field_key: @jobs.price.key).count

    comment = find(".comment-form lexxy-editor [contenteditable]")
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

  test "a board on a phone shows one column at a time, steps between them, and moves a card by its menu" do
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-steps__label", text: "Open · 1 of 3"
    click_on "Next column"
    assert_selector ".board-steps__label", text: "Done · 2 of 3"
    click_on "Previous column"
    assert_selector ".board-steps__label", text: "Open · 1 of 3"

    find(".card[data-row='#{@jobs.roof.id}'] .card__menu").click
    within(".popup--sheet[role=menu]") { click_on "Move to Done" }
    wait_for { @jobs.roof.reload.values[@jobs.status.key] == @jobs.done }
    click_on "Next column"
    within(".board-column[data-column='#{@jobs.done}']") { assert_selector ".card", text: "Roof" }

    find(".card[data-row='#{@jobs.roof.id}']").click
    assert_current_path page_path(@jobs.roof)
  end

  test "the calendar on a phone is a list by day under the month as a strip" do
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-10" })
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "By date", "date_field" => due.key).view
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, calendar, month: "2026-11")
    strip_day = find(".calendar-strip button", text: /\A10\z/)
    assert_match(/1 row\z/, strip_day["aria-label"])
    strip_day.click
    assert_equal "calendar-day-2026-11-10", page.evaluate_script("document.activeElement.closest('h3').id")
    assert_selector ".calendar-list .calendar-entry", text: "Roof"
  end

  test "a touch screen in landscape gets the grid; nothing there needs hover: the open control shows and an error says why on a second tap" do
    add_field(@jobs.table, "Per day", "formula", { "formula" => "{Price} / 0" })
    sign_in_as members(:editor)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
    page.current_window.resize_to(1024, 768)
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
    assert_equal "decimal", find_field("Price")["inputmode"]
    assert_empty phone_problems

    fill_in "Name", with: "Gutters"
    fill_in "Price", with: "80"
    fill_in "Email", with: "sam@example.com"
    click_on "Send"
    assert_selector ".form-card__sent"
    assert Page.rows.where(parent_id: @jobs.table.id, title: "Gutters").exists?
  end
end

require "application_system_test_case"
require_relative "../test_helpers/layout_test_helper"

# A calendar in a real browser: spanning rows, dragging a row (keeping its
# time) and its end, scheduling a row with no date, the keyboard, the range
# in the URL; then the browser's time zone, a viewer and a phone's width.
class CalendarTest < ApplicationSystemTestCase
  include LayoutTestHelper

  setup do
    @jobs = create_jobs_table
    @visit = add_field(@jobs.table, "Visit", "date", { include_time: true })
    @until = add_field(@jobs.table, "Until", "date")
    @day = add_field(@jobs.table, "Day", "date")
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @visit.key => "2026-11-10T19:30:00Z", @until.key => "2026-11-12" }) # 14:30 in New York
    @gate = write.create(@jobs.table, { @jobs.name.key => "Gate", @visit.key => "2026-11-20T14:00:00Z", @day.key => "2026-11-15" }).row
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @calendar = edit.create("layout" => "calendar", "name" => "Visits", "date_field" => @visit.key, "end_date_field" => @until.key).view
    @days = edit.create("layout" => "calendar", "name" => "Days", "date_field" => @day.key).view
  end

  teardown { page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "") }

  test "drag a row to a day keeping its time, drag a span's end, schedule a row with no date, and use the keyboard" do
    in_time_zone "America/New_York"
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @calendar, month: "2026-11")
    assert_selector ".calendar-head__title", text: "November 2026"
    assert_entries "2026-11-10" => %w[Roof], "2026-11-11" => %w[Roof], "2026-11-12" => %w[Roof], "2026-11-13" => [], "2026-11-20" => %w[Gate]
    assert_selector ".calendar-undated .calendar-entry", text: "Fence"
    assert_selector "[data-day='2026-11-20'] .calendar-entry__time", text: "9:00"

    drag entry(@gate, "2026-11-20"), day("2026-11-24")
    assert_entries "2026-11-20" => [], "2026-11-24" => %w[Gate]
    assert_value @gate, @visit, "2026-11-24T14:00:00Z"

    drag entry(@jobs.roof, "2026-11-11"), day("2026-11-18") # grabbed by its middle day: one week on
    assert_entries "2026-11-10" => [], "2026-11-17" => %w[Roof], "2026-11-19" => %w[Roof]
    assert_value @jobs.roof, @visit, "2026-11-17T19:30:00Z"
    assert_value @jobs.roof, @until, "2026-11-19"
    drag find("[data-day='2026-11-19'] [data-end='#{@jobs.roof.id}']"), day("2026-11-21")
    assert_value @jobs.roof, @until, "2026-11-21"
    assert_entries "2026-11-21" => %w[Roof], "2026-11-22" => []

    drag find(".calendar-undated .calendar-entry", text: "Fence"), day("2026-11-05")
    assert_entries "2026-11-05" => %w[Fence]
    assert_value @jobs.fence, @visit, "2026-11-05T14:00:00Z"
    assert_text "Every row has a date."

    day("2026-11-24").click
    send_keys :right
    assert_equal "2026-11-25", page.evaluate_script("document.activeElement.dataset.day")
    send_keys :enter # an empty day: a new row on it
    assert_selector ".row-panel:not([hidden])"
    wait_for { @jobs.table.live_rows.count == 4 }
    added = Page.rows.where(parent_id: @jobs.table.id).order(:id).last
    assert_equal "2026-11-25T14:00:00Z", added.value(@visit)
    send_keys :escape
    wait_for { page.evaluate_script("document.activeElement.dataset.row") == added.id.to_s } # back to the new row
    day("2026-11-24").send_keys(:enter) # a day with rows: its list
    within("[role=dialog]") do
      assert_selector "h2", text: /November 24, 2026|24 November 2026/
      find("input[aria-label='Move Gate to date']").execute_script("this.value = '2026-11-27'")
      assert_unique_ids
      click_on "Move Gate to the date chosen"
    end
    assert_value @gate, @visit, "2026-11-27T14:00:00Z"
    assert_entries "2026-11-27" => %w[Gate]

    click_on "Next month"
    assert_selector ".calendar-head__title", text: "December 2026"
    assert_current_path(/month=2026-12/)
    click_on "Week"
    assert_current_path(/week=2026-11-29/)
  end

  test "an all-day date stays on its day in every time zone of the workspace, a time moves with it; a viewer changes nothing; a phone gets a list" do
    @jobs.roof.then { Rows::Write.new(members(:owner)).update(it, { @day.key => "2026-11-15", @visit.key => "2026-11-15T23:30:00Z" }) }
    sign_in_as members(:viewer)
    { "Pacific/Auckland" => "2026-11-16", "America/Los_Angeles" => "2026-11-15" }.each do |zone, visit_day|
      in_time_zone zone
      visit page_view_path(@jobs.table, @days, month: "2026-11")
      assert_entries "2026-11-15" => %w[Roof Gate], "2026-11-14" => [], "2026-11-16" => []
      visit page_view_path(@jobs.table, @calendar, month: "2026-11")
      assert_entries visit_day => %w[Roof]
    end

    assert_no_button "Set a date for Fence"
    drag entry(@jobs.roof, "2026-11-15"), day("2026-11-03")
    day("2026-11-04").double_click
    day("2026-11-04").send_keys(:enter)
    assert_entries "2026-11-15" => %w[Roof], "2026-11-03" => [], "2026-11-04" => []
    assert_no_selector "[role=dialog]"
    assert_equal 3, @jobs.table.live_rows.count

    # A busy day: its list is a bounded panel that scrolls, 50 rows at a time.
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 120.times.map { { @jobs.name.key => "Busy #{it}", @day.key => "2026-11-20" } })
    visit page_view_path(@jobs.table, @days, month: "2026-11")
    find("[data-day='2026-11-20'] .calendar-day__more", text: "+117 more").click
    within("[role=dialog]") do
      assert_selector ".calendar-day-list [data-row]", count: 50
      assert_operator page.evaluate_script("document.querySelector('.calendar-day-list').getBoundingClientRect().height"), :<=, 480
      page.execute_script("const list = document.querySelector('.calendar-day-list'); list.scrollTop = list.scrollHeight")
      assert_selector ".calendar-day-list [data-row]", count: 100
      assert_button "Show more (20)"
      page.execute_script("const list = document.querySelector('.calendar-day-list'); list.scrollTop = list.scrollHeight")
      assert_selector ".calendar-day-list [data-row]", count: 120
      assert_no_button "Show more", exact: false
    end
    assert_unique_ids

    viewport(360, 740)
    visit page_view_path(@jobs.table, @days, month: "2026-11")
    assert_selector ".calendar-list .calendar-list__day", text: /15/
    assert_selector ".calendar-list .calendar-entry", text: "Gate"
    assert_no_sideways_scroll
  ensure
    viewport(1280, 800)
  end

  test "a calendar dated by a formula shows its rows but never moves them, and says why" do
    next_day = add_field(@jobs.table, "Next visit", "formula", { "formula" => %(DATEADD({Day}, 1, "days")) })
    by_formula = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "Next visits", "date_field" => next_day.key).view
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, by_formula, month: "2026-11")
    assert_entries "2026-11-16" => %w[Gate]
    assert_text "Next visit is a formula, so its dates are worked out from other fields."

    page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", day("2026-11-16"))
    drag entry(@gate, "2026-11-16"), day("2026-11-17")
    assert_entries "2026-11-16" => %w[Gate], "2026-11-17" => []
    assert_equal "2026-11-15", Page.find(@gate.id).value(@day)

    day("2026-11-16").send_keys(:enter)
    within("[role=dialog]") do
      assert_button "Gate"
      assert_no_selector "input[type=date]"
      assert_no_button "Add a row on this day"
      assert_text "Next visit is a formula"
    end
    send_keys :escape
    day("2026-11-03").send_keys(:enter) # an empty day: no row can be dated by a formula
    assert_selector "[role=status]", text: "Next visit is a formula"
    assert_equal 3, @jobs.table.live_rows.count
  end

  private
    # The workspace's zone is what counts (#49): the browser's is another.
    def in_time_zone(zone)
      Workspace.current.update!(time_zone: zone)
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "Asia/Tokyo")
    end

    def day(key)
      find("[role=gridcell][data-day='#{key}']")
    end

    def entry(row, key)
      find("[data-day='#{key}'] .calendar-entry[data-row='#{row.id}']")
    end

    # The titles on each day, read in one go (the calendar redraws).
    def assert_entries(expected)
      read = -> { page.evaluate_script(<<~JS, expected.keys) }
        arguments[0].map(day => [ ...document.querySelectorAll(`[role=gridcell][data-day="${day}"] .calendar-entry .card__title`) ].map(el => el.textContent))
      JS
      wait_for { read.() == expected.values }
    rescue Minitest::Assertion
      assert_equal expected.values, read.(), "the rows on #{expected.keys.join(", ")}"
    end

    def assert_value(row, field, expected)
      wait_for { Page.find(row.id).value(field) == expected }
    rescue Minitest::Assertion
      assert_equal expected, Page.find(row.id).value(field)
    end

    def drag(source, target)
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", target)
      page.driver.browser.action.click_and_hold(source.native).move_by(0, 10).move_to(target.native).move_by(0, 5).release.perform
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end

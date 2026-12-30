require "application_system_test_case"
require_relative "../test_helpers/layout_test_helper"

# A board in a real browser: by the keyboard alone, by dragging (and a
# refused drag undone with a sentence), a second session seeing a move live,
# a viewer with nothing to move, a phone's width, a finger, and a card just
# added to a long column.
class BoardTest < ApplicationSystemTestCase
  include LayoutTestHelper

  setup do
    @jobs = create_jobs_table
    @board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
  end

  test "the board works from the keyboard alone: reach every card, move it by its menu, open it, add a row" do
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    assert_column "Done", %w[Fence], count: 1

    find(".view-tabs__tab[aria-current=page]").send_keys(:tab)
    send_keys :tab until page.evaluate_script("document.activeElement.dataset.row") == @jobs.roof.id.to_s
    send_keys :right
    assert_focused_card "Fence"
    send_keys [ :shift, :f10 ]
    within("[role=menu]") { assert_selector "[role=menuitem]", text: "Move to Open" }
    send_keys :down, :down, :down, :enter # Open row, Open as a page, Move to Open, Move to No value
    assert_column "No value", %w[Fence], count: 1
    assert_column "Done", [], count: 0
    wait_for { @jobs.fence.reload.values[@jobs.status.key].nil? }
    assert_focused_card "Fence"

    send_keys :left, :left
    assert_focused_card "Roof"
    send_keys :enter
    assert_selector ".row-panel:not([hidden]) h2", text: "Roof"
    send_keys :escape
    assert_no_selector ".row-panel:not([hidden])"
    assert_focused_card "Roof"

    find("button[aria-label='Add a row to Open']").send_keys(:enter)
    assert_selector ".row-panel:not([hidden])"
    added = Page.rows.where(parent_id: @jobs.table.id).order(:id).last
    assert_equal @jobs.open, added.values[@jobs.status.key]
    send_keys :escape
    assert_focused_card "Untitled"
    # The column was all loaded, so the new card is in its place at the foot: no note.
    assert_column "Open", %w[Roof Untitled], count: 2
    assert_no_selector ".card__note"

    # At once, before the read the new row set off has answered: that read is
    # overtaken by the move, dropped, and made again after it.
    send_keys [ :shift, :f10 ]
    within("[role=menu]") { click_on "Move up" }
    assert_column "Open", %w[Untitled Roof], count: 2
    wait_for { @jobs.table.live_rows.order(:position, :id).first == added }
    reads = find("[data-controller=board]")["data-reads"].to_i
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "5" }) # someone else: the board reads again
    wait_for { find("[data-controller=board]")["data-reads"].to_i > reads }
    assert_column "Open", %w[Untitled Roof], count: 2

    # exact: drawn again before the click, it is looked up again, and without this "Columns by: Status" comes first.
    click_on "Columns", exact: true
    within("[role=dialog]") { find("label", text: "No value").click }
    assert_no_selector ".board-column[data-column=none]"
    assert_unique_ids
  end

  test "someone else's change updates the board in place: the focused card, its open menu and the column's scroll stay" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 40.times.map { { @jobs.name.key => "Job #{it}", @jobs.status.key => "Open" } })
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-column[data-column='#{@jobs.open}'] .card", count: 41
    find(".card[data-row='#{@jobs.roof.id}']").send_keys([ :shift, :f10 ])
    assert_selector "[role=menu]"
    page.execute_script("document.querySelector('.board-column[data-column=\"#{@jobs.open}\"] .board-column__cards').scrollTop = 200")
    page.execute_script("document.activeElement.closest('[role=menu]').dataset.mark = 'kept'; document.querySelector('.card[data-row=\"#{@jobs.roof.id}\"]').dataset.mark = 'kept'")
    reads = find("[data-controller=board]")["data-reads"].to_i

    Rows::Write.new(members(:owner)).update(@jobs.fence, { @jobs.price.key => "99" }) # another card, another column
    wait_for { find("[data-controller=board]")["data-reads"].to_i > reads }
    assert_selector ".card[data-row='#{@jobs.fence.id}']", text: "$99.00"
    assert_selector "[role=menu][data-mark=kept]"
    assert_selector ".card[data-row='#{@jobs.roof.id}'][data-mark=kept]" # the same element, not a new one
    assert_operator page.evaluate_script("document.querySelector('.board-column[data-column=\"#{@jobs.open}\"] .board-column__cards').scrollTop"), :>=, 190
    send_keys :escape
    wait_for { page.evaluate_script("document.activeElement.dataset.mark") == "kept" }
  end

  test "a card added at the foot of a long column stays in view, with a note, until the member moves on" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 160.times.map { { @jobs.name.key => "Job #{it}", @jobs.status.key => "Open" } })
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-column[data-column='#{@jobs.open}'] .card", count: 50
    reads = find("[data-controller=board]")["data-reads"].to_i

    click_on "Add a row to Open"
    added = nil
    wait_for { (added = Page.rows.where(parent_id: @jobs.table.id).order(:id).last).title == "" }
    find(".row-panel button", text: "Close").click
    wait_for { find("[data-controller=board]")["data-reads"].to_i > reads } # the read the new row set off
    # Still in view: pinned at the foot with a note, or (when scrolling there
    # loaded its place) where it belongs.
    assert_selector ".card[data-row='#{added.id}']"
    last = page.evaluate_script("[ ...document.querySelectorAll('.board-column[data-column=\"#{@jobs.open}\"] .card') ].pop().dataset.row")
    assert_equal added.id.to_s, last
    assert_selector ".card--pinned[data-row='#{added.id}'] .card__note", text: "Just added" if page.has_css?(".board-column__more", wait: 0)
    assert_selector ".board-column__count", text: "162"

    card(@jobs.fence).send_keys([ :shift, :f10 ]) # moving on: another card moves
    within("[role=menu]") { click_on "Move to Open" }
    reads = find("[data-controller=board]")["data-reads"].to_i
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "5" })
    wait_for { find("[data-controller=board]")["data-reads"].to_i > reads }
    # Unpinned: the column shows the view's order, the new row only where it belongs.
    assert_no_selector ".card__note"
    shown = page.evaluate_script("[ ...document.querySelectorAll('.board-column[data-column=\"#{@jobs.open}\"] .card') ].map(el => Number(el.dataset.row))")
    in_order = @jobs.table.live_rows.order(:position, :id).select { it.values[@jobs.status.key] == @jobs.open }.map(&:id)
    assert_equal in_order.first(shown.size), shown
  end

  test "with a finger, a press held still drags a card to another column; a sideways swipe never drags or leaves the page, and on a phone moves a column" do
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "date_field" => add_field(@jobs.table, "Due", "date").key).view
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)
    stay_put

    swipe card(@jobs.roof), by: 160
    swipe card(@jobs.fence), by: -160
    assert_column "Open", %w[Roof], count: 1
    refute page.evaluate_script("document.documentElement.classList.contains('is-dragging')")

    touch :start, card(@jobs.roof)
    wait_for { page.evaluate_script("document.documentElement.classList.contains('is-dragging')") } # held still: the drag starts
    target = column(@jobs.done)
    touch :move, target
    touch :move, x: middle(target).first, y: middle(target).last + 2
    touch :end
    assert_column "Done", %w[Roof Fence], count: 2
    wait_for { @jobs.roof.reload.values[@jobs.status.key] == @jobs.done }
    assert_stayed

    # A phone: the columns are one screen wide and a swipe brings the next one.
    viewport(360, 740)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", [], count: 0
    stay_put
    swipe find(".board-column[data-column='#{@jobs.open}'] .board-column__name"), by: -200
    wait_for { page.evaluate_script("document.querySelector('.board-columns').scrollLeft") > 150 }
    assert_stayed

    viewport(1280, 800)
    visit page_view_path(@jobs.table, calendar, month: "2026-11")
    assert_selector "[role=gridcell][data-day='2026-11-10']"
    stay_put
    swipe find("[role=gridcell][data-day='2026-11-10']"), by: 200
    swipe find("[role=gridcell][data-day='2026-11-12']"), by: -200
    assert_selector "[role=gridcell][data-day='2026-11-10']"
    assert_stayed
  ensure
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    viewport(1280, 800)
  end

  test "dragging a card changes its field at once; a refused drag goes back with the server's sentence; another session sees the move" do
    using_session(:watcher) do
      sign_in_as members(:viewer)
      visit page_view_path(@jobs.table, @board)
      assert_selector "[data-live=connected]"
      assert_column "Open", %w[Roof], count: 1
    end

    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_selector "[data-live=connected]"
    drag card(@jobs.roof), column(@jobs.done)
    assert_column "Done", %w[Roof Fence], count: 2
    wait_for { @jobs.roof.reload.values[@jobs.status.key] == @jobs.done }
    assert_equal 1, Change.where(page: @jobs.roof, member: members(:editor), field_key: @jobs.status.key).count

    using_session(:watcher) { assert_column "Done", %w[Roof Fence], count: 2 }

    members(:editor).update!(role: "viewer") # no longer allowed, and the board does not know yet
    drag card(@jobs.fence), column(@jobs.open)
    assert_text "Not moved: This was deleted, or you can no longer change it."
    assert_column "Done", %w[Roof Fence], count: 2
    assert_equal @jobs.done, @jobs.fence.reload.values[@jobs.status.key]
  end

  test "a viewer gets the board read-only, and at a phone's width it scrolls sideways a column at a time" do
    sign_in_as members(:viewer)
    viewport(360, 740)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    assert_no_button "Add a row to Open"
    assert_no_selector ".card__menu"
    assert_text "This view: columns by Status."
    drag card(@jobs.roof), column(@jobs.done)
    assert_column "Open", %w[Roof], count: 1
    assert_no_sideways_scroll
    assert_equal "mandatory", page.evaluate_script("getComputedStyle(document.querySelector('.board-columns')).scrollSnapType").split.last
  ensure
    viewport(1280, 800)
  end

  private
    # A finger moving sideways from the middle of an element, by pixels.
    # A quick sideways swipe of a finger, made by Chrome in one go at a
    # finger's speed: sent as separate touch events, a busy machine could
    # leave the finger still for longer than the hold that starts a drag
    # (M15: under load the swipe became a drag).
    def swipe(element, by:)
      x, y = middle(element)
      page.driver.browser.execute_cdp("Input.synthesizeScrollGesture", x: x.round, y: y.round, xDistance: by, yDistance: 0,
        gestureSourceType: "touch", speed: 2000, preventFling: true)
    end

    # Marks this page; assert_stayed checks it is still the same page (no
    # navigation, back or reload), whatever events the browser sent.
    def stay_put
      @stay_url = current_url
      page.execute_script("window.stayedHere = true")
    end

    def assert_stayed
      assert_equal @stay_url, current_url, "a swipe left the page"
      assert page.evaluate_script("window.stayedHere === true"), "a swipe reloaded or left the page"
    end

    # A column's heading, where a dragged card lands first.
    def column(id)
      find(".board-column[data-column='#{id}'] .board-column__name")
    end

    def card(row)
      find(".card[data-row='#{row.id}']")
    end

    # The titles in a column, in order, and its count (read in one go, as the board redraws).
    def assert_column(name, titles, count:)
      read = -> { page.evaluate_script(<<~JS, name) }
        (() => {
          const column = [ ...document.querySelectorAll(".board-column") ].find(el => el.querySelector(".board-column__name span")?.textContent === arguments[0])
          return column && [ [ ...column.querySelectorAll(".card .card__title") ].map(el => el.textContent), column.querySelector(".board-column__count").textContent ]
        })()
      JS
      wait_for { read.() == [ titles, count.to_s ] }
    rescue Minitest::Assertion
      assert_equal [ titles, count.to_s ], read.(), "the column #{name}"
    end

    def assert_focused_card(title)
      wait_for { page.evaluate_script("document.activeElement.classList.contains('card') && document.activeElement.querySelector('.card__title').textContent") == title }
    end

    def drag(source, target)
      page.driver.browser.action.click_and_hold(source.native).move_by(0, 10).move_to(target.native).move_by(0, 20).release.perform
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end

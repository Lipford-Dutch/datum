require "application_system_test_case"

# Grid row height & wrapping, row panel prev/next navigation and Duplicate
# table (#77). Find in this table is in grid_find_test.rb (#101).
class GridErgonomicsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @notes = add_field(@jobs.table, "Notes", "long_text")
    @tax = add_field(@jobs.table, "Total", "formula", { "formula" => "{Price} * 1.1", "format" => "currency", "decimals" => 2 })
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @notes.key => "First line of notes\nSecond line of notes\nThird line of notes" })
    @gate = write.create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "250", @jobs.status.key => "Open", @notes.key => "Wooden garden gate" }).row
  end

  test "row height switches between compact, medium and tall, wraps text, and is only for the member until saved" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector ".grid.grid--height-compact"
    assert_equal 32, row_height_px

    click_on "Row height"
    within("[role=dialog]") { choose "Medium (2 lines)" }
    assert_selector ".grid.grid--height-medium"
    assert_equal 56, row_height_px

    click_on "Row height: Medium"
    within("[role=dialog]") { choose "Tall (4 lines)" }
    assert_selector ".grid.grid--height-tall"
    assert_equal 88, row_height_px
    assert_equal "compact", @jobs.table.default_view.reload.row_height # #102: only for them

    # Persists across reload, and is saved for everyone on Save.
    visit page_path(@jobs.table)
    assert_selector ".grid.grid--height-tall"
    assert_equal 88, row_height_px
    click_on "Save for everyone"
    wait_for { @jobs.table.default_view.reload.row_height == "tall" }

    # Viewer can adjust locally without changing the shared view.
    Capybara.reset_sessions!
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector ".grid.grid--height-tall"
    click_on "Row height: Tall"
    within("[role=dialog]") { choose "Compact (1 line)" }
    assert_selector ".grid.grid--height-compact"
    assert_equal "tall", @jobs.table.default_view.reload.row_height
  end

  test "row panel previous and next navigation steps through sorted rows by button and keyboard" do
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view,
      "sorts" => [ { "field" => @jobs.price.key, "direction" => "asc" } ])
    # Sorted order: Gate (250), Fence (450.5), Roof (1200)
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row='#{@gate.id}']"

    find("[role=row][data-row='#{@gate.id}']").hover # the open button shows on the hovered row
    find("[role=row][data-row='#{@gate.id}'] [data-open]").click
    assert_selector ".row-panel:not([hidden])"
    assert_selector ".row-panel__pos", text: "1 of 3"
    assert_selector "button[aria-label='Previous row'][disabled]"
    assert_selector "button[aria-label='Next row']:not([disabled])"
    assert_selector ".row-panel__body input[value='Gate']"

    # Step forward with Next button -> Fence
    find("button[aria-label='Next row']").click
    assert_selector ".row-panel__pos", text: "2 of 3"
    assert_selector ".row-panel__body input[value='Fence']"

    # Step forward with keyboard J (when focused on panel header button, not typing in an input) -> Roof
    find("button[aria-label='Next row']").send_keys("j")
    assert_selector ".row-panel__pos", text: "3 of 3"
    assert_selector ".row-panel__body input[value='Roof']"
    assert_selector "button[aria-label='Next row'][disabled]"

    # Typing 'k' inside an input must NOT navigate away.
    title_input = find(".row-panel__body input[value='Roof']")
    title_input.click
    title_input.send_keys("k")
    assert_selector ".row-panel__pos", text: "3 of 3"

    # Step back with keyboard K when focus is on Close button -> Fence
    within(".row-panel__head") { find("button", text: "Close").send_keys("k") }
    assert_selector ".row-panel__pos", text: "2 of 3"
    assert_selector ".row-panel__body input[value='Fence']"

    # B18: plain Up and Down are the panel's own, to scroll it; Alt+Down steps.
    within(".row-panel__head") { find("a", text: "Open as a page").send_keys(:down) }
    assert_selector ".row-panel__pos", text: "2 of 3"
    assert_selector ".row-panel__body input[value='Fence']"
    within(".row-panel__head") { find("a", text: "Open as a page").send_keys([ :alt, :down ]) }
    assert_selector ".row-panel__pos", text: "3 of 3"
    assert_selector "button[aria-label='Previous row'][title='Previous row (K or Alt+↑)']"
  end

  test "the row panel starts at the top of each row it steps to, by J, K, Alt+arrows, Previous and Next" do
    12.times { |n| add_field(@jobs.table, "Note #{n}", "text") }
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    find("[role=row][data-row='#{@jobs.roof.id}'] [data-open]").click
    assert_selector ".row-panel__body input[value='Roof']"
    steps = [
      -> { find("button[aria-label='Next row']").click },
      -> { find("button[aria-label='Previous row']").click },
      -> { within(".row-panel__head") { find("button", text: "Close").send_keys("j") } },
      -> { within(".row-panel__head") { find("button", text: "Close").send_keys("k") } },
      -> { within(".row-panel__head") { find("a", text: "Open as a page").send_keys([ :alt, :down ]) } },
      -> { within(".row-panel__head") { find("a", text: "Open as a page").send_keys([ :alt, :up ]) } }
    ]
    steps.each_with_index do |step, k|
      assert_no_selector ".row-panel turbo-frame[busy]" # the row's page has come
      # Scrolled down, and still so when read again (the last step's page may land late).
      page.document.synchronize do
        scrolled = page.evaluate_script("(p => { p.scrollTop = 120; return p.scrollTop })(document.querySelector('.row-panel'))")
        raise Capybara::ElementNotFound, "the panel did not scroll (#{k})" unless scrolled.positive?
      end
      before = find(".row-panel__pos").text
      step.call
      assert_no_selector ".row-panel__pos", text: /\A#{Regexp.escape(before)}\z/
      assert_no_selector ".row-panel turbo-frame[busy]"
      assert_equal 0, page.evaluate_script("document.querySelector('.row-panel').scrollTop"), "step #{k} starts at the top"
    end
  end

  test "duplicate table creates structure-only and with-rows copies from the table menu" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)

    # Structure-only duplicate
    find("summary[aria-label='Page actions']").click
    click_on "Duplicate table…"
    within("#duplicate-table-dialog") do
      fill_in "New table name", with: "Jobs Structure Only"
      click_on "Duplicate table"
    end
    assert_field "Title", with: "Jobs Structure Only"
    assert_text "No rows yet."
    assert_selector "[role=columnheader]", text: "Total"

    # Duplicate with rows
    visit page_path(@jobs.table)
    find("summary[aria-label='Page actions']").click
    click_on "Duplicate table…"
    within("#duplicate-table-dialog") do
      fill_in "New table name", with: "Jobs With Data"
      check "Copy rows as well (structure only when unticked)"
      click_on "Duplicate table"
    end
    assert_field "Title", with: "Jobs With Data"
    assert_text "Jobs With Data is created. Its rows are being copied."
    assert_text "Copying rows… 0 of 3 done."
    # The copy's page asks every two seconds how far the rows have got, and opens the table again once they are in.
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_selector "[role=row][data-row]", count: 3
    assert_selector "[role=gridcell]", text: "$1,320.00"
  end

  private
    def row_height_px
      assert_selector ".grid-body .grid-row"
      page.evaluate_script("document.querySelector('.grid-body .grid-row').getBoundingClientRect().height").round
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end

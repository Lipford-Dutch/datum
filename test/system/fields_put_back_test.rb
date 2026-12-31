require "application_system_test_case"

# Back to a page that is loaded anew: its fields show what is stored, and what a
# browser puts back in them is not saved. The forms tell the browser to put
# nothing back; "unheeded" is a browser that does all the same (typed_early.js).
class FieldsPutBackSystemTest < ApplicationSystemTestCase
  # Pages as from a server that did not say it.
  module Unheeded
    mattr_accessor :on
    def call(env)
      super.then { |status, headers, body| Unheeded.on && headers["content-type"].to_s.start_with?("text/html") ? [ status, headers.except("content-length"), [ whole(body).gsub(' autocomplete="off"', "") ] ] : [ status, headers, body ] }
    end

    private
      def whole(body) = String.new.tap { |text| body.each { text << it } }.force_encoding("UTF-8").tap { body.close if body.respond_to?(:close) }
  end
  Rails.application.class.prepend(Unheeded)

  setup do
    @jobs = create_jobs_table
    sign_in_as members(:owner)
  end

  teardown { Unheeded.on = false }

  { "" => false, ", unheeded" => true }.each do |how, unheeded|
    [ :back, :forward ].each do |way|
      test "a row's fields, #{way}#{how}" do
        Unheeded.on = unheeded
        a_row_keeps_what_is_stored way
      end
    end

    test "a page's title and body#{how}" do
      Unheeded.on = unheeded
      visit page_path(pages(:handbook))
      fill_in "Title", with: "Mine"
      rich_text_editor(".page-form").click
      rich_text_editor(".page-form").send_keys "My words"
      settled { pages(:handbook).reload.then { it.title == "Mine" && it.body.to_plain_text == "My words" } }
      come_again { pages(:handbook).reload.update!(title: "Theirs", body: "") }
      assert_field "Title", with: "Theirs"
      assert_equal [ "Theirs", "" ], pages(:handbook).reload.then { [ it.title, it.body.to_plain_text ] }
    end

    test "a workspace's setting#{how}" do
      Unheeded.on = unheeded
      Workspace.current.update!(week_start: 0)
      visit workspace_path
      assert_no_button "Save"
      select "Monday", from: "Weeks in calendars start on"
      assert_selector ".setting .save-status", text: "Weeks now start on Monday."
      come_again { Workspace.current.update!(week_start: 3) }
      assert_select "Weeks in calendars start on", selected: "Wednesday"
      assert_equal 3, Workspace.current.reload.week_start
    end

    test "an import's preview#{how}" do
      Unheeded.on = unheeded
      import = upload_import("Name,Price\nRoof,5\n")
      visit import_path(import)
      fill_in "Name of the new table", with: "Mine"
      settled { import.reload.name == "Mine" }
      come_again { import.reload.change("name" => "Theirs") }
      assert_field "Name of the new table", with: "Theirs"
      assert_equal "Theirs", import.reload.name
    end

    test "a row's fields in the grid's side panel#{how}" do
      Unheeded.on = unheeded
      visit page_path(@jobs.table)
      find("[data-row='#{@jobs.roof.id}']", match: :first).hover
      find("[role=row][data-row='#{@jobs.roof.id}'] [data-open]").click
      within(".row-panel") { select "Done", from: "Status" }
      assert_selector ".row-panel .row-form .save-status", text: /\ASaved\z/
      come_again { Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.status.key => nil }) }
      assert_nil @jobs.roof.reload.value(@jobs.status)
    end
  end

  private
    def a_row_keeps_what_is_stored(way)
      notes, tick, day, who = { "Notes" => "long_text", "Tick" => "checkbox", "Day" => "date", "Who" => "person" }.map { |name, type| add_field(@jobs.table, name, type) }
      fields = [ @jobs.status, @jobs.price, notes, tick, day, who ]
      stored = -> { @jobs.roof.reload.then { |row| fields.map { row.input_value(it) rescue row.value(it) } } }
      visit page_path(@jobs.roof)
      select "Done", from: "Status"
      select "Eddie Editor", from: "Who"
      check "Tick"
      fill_in "Day", with: Date.new(2026, 3, 4)
      fill_in "Price", with: "321"
      fill_in "Notes", with: "Mine"
      find_field("Notes").send_keys(:tab)
      settled { page.has_selector?(".row-form .save-status", text: /\ASaved\z/, wait: 0) && @jobs.roof.reload.value(notes) == "Mine" && @jobs.roof.value(day).present? && @jobs.roof.value(tick) }
      mine = stored.call
      come_again way do
        Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.status.key => nil, @jobs.price.key => 5, notes.key => "Theirs", tick.key => false, day.key => "2026-05-06", who.key => members(:viewer).id })
        @theirs = stored.call
        assert mine.zip(@theirs).none? { |one, other| one == other }, [ mine, @theirs ].inspect
      end
      assert_field "Notes", with: "Theirs"
      assert_equal @theirs, stored.call
      assert_equal "", find(".row-form .save-status").text
    end

    # Leaves for another address, as by a bookmark, or Back to the one before,
    # and comes again. A page with an unload listener is not kept in memory, so
    # it is loaded anew.
    def come_again(way = :back)
      here = page.current_path
      page.execute_script("window.earlier = true; addEventListener('unload', () => {}); setTimeout(() => #{way == :back ? "location.href = '/account'" : "history.back()"})")
      assert_no_current_path here
      yield
      page.execute_script("setTimeout(() => history.#{way}())")
      assert_current_path here
      sleep 1.5 # a save would have started by now
      assert_nil page.evaluate_script("window.earlier"), "loaded anew"
    end
end

require "application_system_test_case"
require_relative "../test_helpers/phone_test_helper"

# M13's screens on a phone (M14's rules: no sideways scroll, 16px inputs,
# 44px tap targets, named controls, headings in order), at a small and a
# large phone, portrait and landscape; then search and an export from a
# phone, and an import's preview keeping what was typed through a rotation
# and a reload.
class ImportExportSearchPhoneTest < ApplicationSystemTestCase
  include PhoneTestHelper

  setup do
    @jobs = create_jobs_table
    pages(:handbook).update_body("<p>Bring a zephyr fan.</p>", version: pages(:handbook).body_version)
    @board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    due = add_field(@jobs.table, "Due", "date")
    @calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "name" => "By date", "date_field" => due.key).view
  end

  teardown { desktop_size }

  test "search, import, the report and exports keep the phone rules" do
    preview = upload_import("Name,Price,Due\nRoof,1200,03/04/2026\nGate,lots,01/02/2026\n", member: members(:owner))
    done = import_now("Name,Price\nRoof,1200\nGate,lots\n", "done.csv", choices: { "columns" => { "1" => { "type" => "number" } } })
    sign_in_as members(:owner)
    {
      "the search page" => [ search_path, "#search_page_q" ],
      "search results" => [ search_path(q: "zephyr"), ".search-item" ],
      "a file to import" => [ new_import_path, "input[type=file]" ],
      "an import's preview" => [ import_path(preview), ".import-preview" ],
      "an import's report" => [ import_path(done), ".import-report" ],
      "a table, with its export" => [ page_path(@jobs.table), ".row-card" ],
      "a board, with its export" => [ page_view_path(@jobs.table, @board), ".card" ],
      "a calendar, with its export" => [ page_view_path(@jobs.table, @calendar), ".calendar-strip" ],
      "the workspace export" => [ exports_path, "h1" ]
    }.each do |name, (path, ready)|
      desktop_size
      visit path
      assert_phone_ready name, ready: ready
    end
    [ @jobs.table.default_view, @board, @calendar ].each do |view|
      visit page_view_path(@jobs.table, view)
      assert_link "Export this view to CSV", href: page_view_export_path(@jobs.table, view)
    end
  end

  test "on a phone, the header's search button opens search, which finds a page" do
    sign_in_as members(:editor)
    phone_size
    visit root_path
    assert_no_selector "#header_search", visible: true
    click_on "Search"
    assert_selector "h1", text: "Search"
    wait_for { page.evaluate_script("document.activeElement.id") == "search_page_q" }
    fill_in "search_page_q", with: "zeph"
    click_on "Search", class: "button"
    assert_selector ".search-item__link", text: "Handbook"
    assert_selector "mark", text: "zephyr"
  end

  test "an import's preview keeps what was typed through a rotation and a reload, and a select change draws it again" do
    import = upload_import("Name,Price,Due\nRoof,1200,03/04/2026\nGate,lots,01/02/2026\n", member: members(:owner))
    sign_in_as members(:owner)
    phone_size
    visit import_path(import)
    fill_in "import_column_1_name", with: "Cost each"
    fill_in "import[name]", with: "Roofs and gates"
    assert_text "Saved"
    page.current_window.resize_to(640, 360) # turned sideways
    assert_field "import_column_1_name", with: "Cost each"
    visit import_path(import)
    assert_field "import_column_1_name", with: "Cost each"
    assert_field "import[name]", with: "Roofs and gates"

    select "Day first (03/04/2026 is 3 April)", from: "import_column_2_date_format"
    assert_no_text "Choose how the dates in Due are written"
    assert_field "import_column_1_name", with: "Cost each"
    assert_equal "dmy", import.reload.columns[2]["date_format"]
  end
end

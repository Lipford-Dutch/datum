require "application_system_test_case"
require_relative "../test_helpers/layout_test_helper"

# Board column management (#77): adding, renaming and reordering single-select
# columns inline from the board header, while keeping viewers and public links
# strictly read-only.
class BoardColumnManagementTest < ApplicationSystemTestCase
  include LayoutTestHelper

  setup do
    @jobs = create_jobs_table
    @board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
  end

  test "editor adds, renames and reorders board columns without breaking row values" do
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    assert_column "Done", %w[Fence], count: 1

    # Add a new column inline.
    click_on "Add a column"
    fill_in "New column name", with: "In Review"
    click_on "Add"
    assert_column "In Review", [], count: 0
    wait_for { @jobs.status.reload.value_type.choices.map { it["name"] } == [ "Open", "Done", "In Review" ] }

    # Rename a column inline without breaking existing row values.
    find("button[aria-label='Options for the column Open']").click
    within("[role=menu]") { click_on "Rename column" }
    input = find(".board-column__rename-input")
    input.fill_in with: "Queued"
    within(".board-column__rename") { click_on "Save" }
    assert_column "Queued", %w[Roof], count: 1
    assert_equal @jobs.open, @jobs.roof.reload.values[@jobs.status.key]
    assert_equal [ "Queued", "Done", "In Review" ], @jobs.status.reload.value_type.choices.map { it["name"] }

    # Reorder columns via Move right / Move left.
    find("button[aria-label='Options for the column Queued']").click
    within("[role=menu]") { click_on "Move right" }
    wait_for { @jobs.status.reload.value_type.choices.map { it["name"] } == [ "Done", "Queued", "In Review" ] }
    wait_for { all(".board-column").map { it["data-name"] } == [ "Done", "Queued", "In Review", "No value" ] }

    find("button[aria-label='Options for the column In Review']").click
    within("[role=menu]") { click_on "Move left" }
    wait_for { @jobs.status.reload.value_type.choices.map { it["name"] } == [ "Done", "In Review", "Queued" ] }
    wait_for { all(".board-column").map { it["data-name"] } == [ "Done", "In Review", "Queued", "No value" ] }

    # Existing rows stay intact after reload.
    visit page_view_path(@jobs.table, @board)
    assert_equal [ "Done", "In Review", "Queued", "No value" ], all(".board-column").map { it["data-name"] }
    assert_column "Queued", %w[Roof], count: 1
    assert_column "Done", %w[Fence], count: 1
  end

  test "viewer and public link see no column add, rename or reorder controls" do
    sign_in_as members(:viewer)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    assert_no_selector ".board-add-column"
    assert_no_selector ".board-column__menu"
    assert_no_selector ".board-column__head--draggable"

    # Public link is strictly read-only too.
    token = Sharing.new(members(:owner), @jobs.table).create_link.token
    Capybara.reset_sessions!
    visit public_link_page_path(token: token)
    assert_text "Roof"
    assert_no_selector ".board-add-column"
    assert_no_selector ".board-column__menu"
  end

  private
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

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end

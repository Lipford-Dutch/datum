require "application_system_test_case"
require_relative "../test_helpers/layout_test_helper"
require_relative "../test_helpers/phone_test_helper"

# Board column management (#77): adding, renaming and reordering single-select
# columns inline from the board header, while keeping viewers and public links
# strictly read-only.
class BoardColumnManagementTest < ApplicationSystemTestCase
  include LayoutTestHelper
  include PhoneTestHelper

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

  test "adding a column with a name the field already has, ignoring capitals, says so and adds nothing" do
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_column "Open", %w[Roof], count: 1
    click_on "Add a column"
    fill_in "New column name", with: "open"
    click_on "Add"
    assert_selector "[role=status]", text: "There is already a column called Open."
    assert_field "New column name", with: "open"
    assert_equal [ "Open", "Done" ], @jobs.status.reload.value_type.choices.map { it["name"] }
    assert_equal [ "Open", "Done", "No value" ], all(".board-column").map { it["data-name"] }
  end

  test "renaming a column updates the formulas that name it, and says which, and which to check" do
    assert Fields::Shape.new(members(:owner), @jobs.table).add(name: "Still open", type: "formula", options: { "formula" => %(IF({Status} = "Open", 1, 0)) }).ok?
    assert Fields::Shape.new(members(:owner), @jobs.table).add(name: "Starts", type: "formula", options: { "formula" => %(LEFT({Status}, 2) = "Op") }).ok?
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    find("button[aria-label='Options for the column Open']").click
    within("[role=menu]") { click_on "Rename column" }
    find(".board-column__rename-input").fill_in with: "Queued"
    within(".board-column__rename") { click_on "Save" }
    assert_selector "[role=status]", text: "Renamed Open to Queued, updated 1 formula that named it: Still open, " \
      "and left 1 formula that reads Status another way: Starts. Check it."
    still_open = @jobs.table.fields.reload.find { it.name == "Still open" }
    assert_equal %(IF({Status} = "Queued", 1, 0)), still_open.value_type.display
    assert_equal 1, @jobs.roof.reload.values[still_open.key]
  end

  test "on a phone, Next steps on to Add a column after the last column" do
    sign_in_as members(:editor)
    phone_size
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-steps__label", text: "Open · 1 of 4"
    3.times { click_on "Next column" }
    assert_selector ".board-steps__label", text: "Add a column · 4 of 4"
    assert_button "Next column", disabled: true
    click_on "Add a column"
    fill_in "New column name", with: "Waiting"
    click_on "Add"
    wait_for { @jobs.status.reload.value_type.choices.map { it["name"] } == [ "Open", "Done", "Waiting" ] }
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

require "application_system_test_case"
require_relative "../test_helpers/phone_test_helper"

# Choice colors in a real browser: chips in the grid and its list editor, a
# choice added there taking a color, a board's column headings (its cards
# not repeating them), a color chosen by keyboard alone, and a phone's width.
class ChoiceColorsSystemTest < ApplicationSystemTestCase
  include PhoneTestHelper

  setup do
    @jobs = create_jobs_table
  end

  teardown { desktop_size }

  test "the grid draws choices as chips in their colors, the editor lists them so, and a choice added there takes a color" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=gridcell] .chip.chip--option.chip--gray", text: "Open"
    assert_selector "[role=gridcell] .chip.chip--option.chip--red", text: "Done"

    assert_selector "[role=row][data-row]", minimum: 1
    (all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")).send_keys(:tab)
    assert_selector "[role=grid] :focus"
    send_keys :right, :right, :enter
    within(".grid-editor [role=listbox]") do
      assert_selector "[role=option] .chip.chip--gray", text: "Open"
      assert_selector "[role=option] .chip.chip--red", text: "Done"
    end
    send_keys "Waiting"
    send_keys :down until page.evaluate_script("document.querySelector('.grid-editor__option--active')?.classList.contains('grid-editor__option--add')")
    send_keys :enter
    assert_selector "[role=gridcell] .chip.chip--option.chip--orange", text: "Waiting"
    assert_equal "orange", @jobs.status.reload.value_type.choices.last["color"]
  end

  test "a lookup of a select stays a neutral chip, the choice's name on it" do
    shop = create_shop
    stage = add_field(shop.customers, "Stage", "single_select", { choices: [ { "name" => "Lead", "color" => "blue" } ] })
    Rows::Write.new(members(:owner)).update(Page.find(shop.acme.id), { stage.key => "Lead" })
    add_field(shop.jobs, "Customer stage", "lookup", { "link" => shop.key("Customer"), "field" => stage.key })
    sign_in_as members(:editor)
    visit page_path(shop.jobs)
    assert_selector "[role=gridcell] .chip", text: "Lead", minimum: 2
    assert_no_selector "[role=gridcell] .chip--option"
  end

  test "a board heads each column with its choice's chip and leaves it off the cards" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    board.update!(card_fields: [ @jobs.price.key, @jobs.status.key ])
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, board)
    assert_selector ".board-column__name .chip.chip--option.chip--gray", text: "Open"
    assert_selector ".board-column__name .chip.chip--option.chip--red", text: "Done"
    assert_selector ".board-column[data-column=none] .board-column__name span:not(.chip)", text: "No value"
    assert_selector ".card", text: "Roof"
    assert_no_selector ".card .chip--option"
  end

  test "a choice's color is chosen and saved from the keyboard alone, its chip following" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    find("#fields > summary", text: "Fields").send_keys(:enter)
    a_moment_later
    find("summary[aria-label='Change Status']").send_keys(:enter)
    choices = find("details.choices summary", text: "Choices of Status")
    a_moment_later
    choices.send_keys(:enter)
    select = find_field("Color of Done")
    assert_equal "red", select.value
    select.send_keys("gre") # typing picks Green, as on any select
    assert_equal "green", select.value
    assert_selector ".choice-color .chip.chip--green", text: "Done"
    find_button("Save choices").send_keys(:enter)
    wait_for { @jobs.status.reload.value_type.choices.last["color"] == "green" }
  end

  test "on a phone the chips show on the list of rows and on a row, keeping the phone rules" do
    tags = add_field(@jobs.table, "Tags", "multi_select", { choices: [ "Roof", { "name" => "Rush", "color" => "pink" } ] })
    Rows::Write.new(members(:owner)).update(@jobs.roof, { tags.key => %w[Rush] })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    phone_size
    assert_selector ".row-card .chip.chip--option.chip--pink", text: "Rush"
    assert_phone_ready "a table's rows", ready: ".row-card"
    visit page_path(@jobs.roof)
    assert_selector "label .chip.chip--pink", text: "Rush"
    assert_phone_ready "a row", ready: "#row_values"
  end
end

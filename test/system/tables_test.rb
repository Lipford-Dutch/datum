require "application_system_test_case"

class TablesTest < ApplicationSystemTestCase
  test "an editor makes a table from the sidebar, adds a field and a row in the grid, and fills the row in beside it" do
    sign_in_as members(:editor)
    click_on "Add a table"
    fill_in "Title", with: "Jobs"
    assert_selector ".save-status", text: "Saved"

    find("[role=columnheader][aria-label='Add a field']").click
    within("[role=dialog][aria-label='Add a field']") do
      fill_in "Name", with: "Price"
      select "Currency", from: "Type"
      click_on "Add field"
    end
    assert_selector "[role=columnheader]", text: "Price"

    click_on "Add a row"
    find(".grid-editor input").send_keys("Roof", :tab)
    assert_no_selector ".grid-editor"
    send_keys "1200", :enter
    assert_selector "[role=gridcell]", text: "$1,200.00"

    find("[role=row]", text: "Roof").hover
    click_on "Open Roof"
    within(".row-panel") do
      assert_field "Price", with: "1200.00"
      fill_in "Price", with: "1300"
      click_on "Save"
      assert_text "Saved."
    end
    assert_selector "[role=gridcell]", text: "$1,300.00"
    assert_no_sideways_scroll
  end
end

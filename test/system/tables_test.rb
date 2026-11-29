require "application_system_test_case"

class TablesTest < ApplicationSystemTestCase
  test "an editor makes a table from the sidebar, adds a field and a row, and fills the row in" do
    sign_in_as members(:editor)
    click_on "Add a table"
    fill_in "Title", with: "Jobs"
    assert_selector ".save-status", text: "Saved"

    within("#new_field") do
      fill_in "Name", with: "Price"
      select "Currency", from: "Type"
      click_on "Add field"
    end
    assert_selector "#fields .field-item__name", text: "Price"

    fill_in "new_row_title", with: "Roof"
    click_on "Add row"
    click_on "Roof"

    fill_in "Price", with: "1200"
    click_on "Save"
    assert_text "Saved."
    assert_field "Price", with: "1200.00"

    within(".breadcrumb") { click_on "Jobs" }
    assert_selector "#rows td", text: "$1,200.00"
    assert_no_sideways_scroll
  end
end

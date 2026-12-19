require "application_system_test_case"

class ImportAppendSystemTest < ApplicationSystemTestCase
  test "an editor appends rows from the table menu and reads the report" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    find("summary[aria-label='Page actions']").click
    click_on "Import rows"
    file = uploaded("nAme,Cost,Ignore\nGate,42,x\nDeck,lots,y\n")
    attach_file "File", file.path
    perform_enqueued_jobs(only: ImportReadJob) do
      click_on "Preview"
      assert_field "nAme", with: jobs.name.key
    end
    assert_field "Ignore", with: ""
    select "Price", from: "Cost"
    assert_selector "#import_column_1_target option[selected]", text: "Price", visible: :all
    perform_enqueued_jobs(only: BulkTaskJob) do
      click_on "Import 2 rows"
      assert_text "Imported 2 rows into Jobs."
    end
    assert_selector ".import-report tr", text: /3 Price lots/
    assert_equal "$42.00", imported(jobs.table)["Gate"]["Price"]
    assert_equal 4, jobs.table.live_rows.count
  end
end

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
      assert_message "Imported 2 rows into Jobs."
    end
    assert_selector ".import-report tr", text: /3 Price lots/
    assert_equal "$42.00", imported(jobs.table)["Gate"]["Price"]
    assert_equal 4, jobs.table.live_rows.count
  end

  test "the preview lists the values that are not choices yet and adds them, unless unticked; year-first dates are not asked about" do
    jobs = create_jobs_table
    Fields::Shape.new(members(:owner), jobs.table).add(name: "Due", type: "date")
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    find("summary[aria-label='Page actions']").click
    click_on "Import rows"
    file = uploaded("Name,Status,Due\nGate,Lost,2027-01-05\nDeck,Done,soon\n")
    attach_file "File", file.path
    perform_enqueued_jobs(only: ImportReadJob) do
      click_on "Preview"
      assert_field "Status", with: jobs.status.key
    end
    within("fieldset", text: "Values that are not choices yet") { assert_text "Status: Lost" }
    assert_checked_field "Add these choices"
    assert_no_field "Dates are written"
    take_screenshot_as "import-preview-new-choices"

    uncheck "Add these choices"
    assert_text "Unticked, these values are left blank and listed in the report."
    a_moment_later
    check "Add these choices"
    assert_no_text "Unticked"
    perform_enqueued_jobs(only: BulkTaskJob) do
      click_on "Import 2 rows"
      assert_message "Imported 2 rows into Jobs."
    end
    assert_equal "Lost", imported(jobs.table)["Gate"]["Status"]
    assert_equal "2027-01-05", imported(jobs.table)["Gate"]["Due"]
    assert_selector ".import-report tr", text: /3 Due soon/
  end

  private
    # A screenshot for the PR's reviewer, when SCREENSHOTS names a folder.
    def take_screenshot_as(name)
      dir = ENV["SCREENSHOTS"].presence or return
      page.save_screenshot(File.join(dir, "#{name}.png"))
    end
end

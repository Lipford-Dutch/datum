require "test_helper"

# Importing through the screens: upload, preview, choose, start, see the
# progress and the report. An import is its member's own.
class ImportsControllerTest < ActionDispatch::IntegrationTest
  CONTENT = "Name,Price,Due\nRoof,1200,03/04/2026\nGate,lots,01/02/2026\n".freeze

  test "an editor maps columns in an existing table and sees the destination field in the report" do
    jobs = create_jobs_table
    total = add_field(jobs.table, "Total", "formula", { formula: "{Price} * 2" })
    sign_in_as members(:editor)
    get page_path(jobs.table)
    assert_select "a[href=?]", new_import_path(table_id: jobs.table.id), text: "Import rows"
    post imports_path, params: { table_id: jobs.table.id, file: uploaded("NAME,Cost\nGate,lots\n") }
    perform_enqueued_jobs(only: ImportReadJob)
    import = Import.last
    get import_path(import)
    assert_select "#import_column_0_target option[selected]", text: "Name"
    assert_select "option[value=?]", total.key, count: 0
    patch import_path(import), params: { import: { columns: { "1" => { target: total.key } } } }
    assert_response :unprocessable_entity
    patch import_path(import), params: { import: { columns: { "1" => { target: jobs.name.key } } } }
    follow_redirect!
    assert_select "[role=alert]", text: /Only one column can go into Name/
    assert_select "button[disabled]", text: "Import 1 row"
    patch import_path(import), params: { import: { columns: { "1" => { target: jobs.price.key } } } }
    post import_start_path(import)
    perform_enqueued_jobs(only: BulkTaskJob)
    get import_path(import)
    assert_includes response.body, "Imported 1 row into Jobs."
    assert_includes import.reload.report_csv, "2,Price,lots,"
  end

  test "an append observes the workspace upload limit before keeping the file" do
    previous = ENV["DATUM_MAX_UPLOAD_MB"]
    ENV["DATUM_MAX_UPLOAD_MB"] = "1"
    table = create_jobs_table.table
    sign_in_as members(:editor)
    get new_import_path(table_id: table.id)
    assert_includes response.body, "Up to 1 MB"
    assert_no_difference "Import.count" do
      post imports_path, params: { table_id: table.id, file: uploaded("Name\n" + "x" * 1.megabyte) }
      assert_response :content_too_large
    end
  ensure
    ENV["DATUM_MAX_UPLOAD_MB"] = previous
  end

  test "viewers cannot open or submit the table import and restricted tables stay private" do
    table = create_jobs_table.table
    sign_in_as members(:viewer)
    get page_path(table)
    assert_select "a", text: "Import rows", count: 0
    get new_import_path(table_id: table.id)
    assert_response :not_found
    post imports_path, params: { table_id: table.id, file: uploaded(CONTENT) }
    assert_response :not_found
    sign_out

    sign_in_as members(:editor)
    get new_import_path(table_id: pages(:projects).id)
    assert_response :not_found
    import = upload_import(CONTENT, member: members(:editor), table: table)
    Sharing.new(members(:owner), table).restrict
    get new_import_path(table_id: table.id)
    assert_response :not_found
    post imports_path, params: { table_id: table.id, file: uploaded(CONTENT) }
    assert_response :not_found
    get import_path(import)
    assert_response :not_found
    patch import_path(import), params: { import: { header: "1" } }
    assert_response :not_found
    post import_start_path(import)
    assert_response :not_found
    get import_report_path(import, format: :csv)
    assert_response :not_found
    assert_equal "preview", import.reload.state
  end

  test "an editor uploads a file, sees the preview, chooses, starts it, and reads the report" do
    sign_in_as members(:editor)
    get new_import_path(parent_id: pages(:projects).id)
    assert_response :success

    post imports_path, params: { parent_id: pages(:projects).id, file: uploaded(CONTENT) }
    import = Import.last
    assert_redirected_to import_path(import)
    get import_path(import)
    assert_includes response.body, "Reading the file…", "the request only keeps the file; it is read in the background"
    perform_enqueued_jobs(only: ImportReadJob)
    get import_path(import, frame: "progress")
    assert_select "[data-poll-visit-value=?]", import_path(import), message: "once read, the progress opens the preview"
    get import_path(import)
    assert_response :success
    assert_select "select[name='import[columns][1][type]'] option[selected]", text: "Text", count: 1, message: "lots is not a number, so Price is guessed text"
    assert_select "select[name='import[columns][2][date_format]']"
    assert_includes response.body, "Choose how the dates in Due are written"
    assert_select "button[disabled]", text: "Create the table and import 2 rows"
    assert_not Page.exists?(kind: "table", title: "jobs"), "the preview makes nothing"

    patch import_path(import), params: { import: { name: "Roofs", columns: { "1" => { type: "number" }, "2" => { date_format: "mdy" } } } }
    assert_redirected_to import_path(import)
    get import_path(import)
    assert_includes response.body, "datum guessed text."
    post import_start_path(import)
    assert_redirected_to import_path(import)
    perform_enqueued_jobs(only: BulkTaskJob)

    get import_path(import, frame: "progress")
    assert_select "turbo-frame#import_progress"
    assert_includes response.body, "Imported 2 rows into Roofs."
    assert_select "td", text: "Price is not a number: write it like 1234.5 or 1,234.5."
    table = import.reload.table
    assert_equal pages(:projects), table.parent
    get import_report_path(import, format: :csv)
    assert_response :success
    assert response.body.start_with?("\uFEFFLine,Field,Value,Problem")
    assert_includes response.body, "3,Price,lots,"
  end

  test "a file datum will not read is refused with a sentence, and nothing is kept" do
    sign_in_as members(:editor)
    assert_no_difference -> { Import.count } do
      post imports_path, params: { file: uploaded("%PDF-1.4", "plan.pdf") }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "datum imports .csv, .tsv and .xlsx files; plan.pdf is not one."
  end

  test "a running import can be cancelled, and the table it made goes" do
    sign_in_as members(:editor)
    post imports_path, params: { file: uploaded(CONTENT) }
    perform_enqueued_jobs(only: ImportReadJob)
    import = Import.last
    patch import_path(import), params: { import: { columns: { "2" => { date_format: "mdy" } } } }
    post import_start_path(import)
    table_id = import.reload.table_id
    get page_path(table_id)
    assert_includes response.body, "Rows are being imported from jobs.csv."
    post import_cancellation_path(import)
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "cancelled", import.reload.state
    get page_path(table_id)
    assert_response :not_found
  end

  test "an import is its member's own; a viewer cannot import; signed out goes to sign in" do
    import = upload_import(CONTENT, member: members(:editor))
    sign_in_as members(:owner)
    get import_path(import)
    assert_response :not_found
    post import_start_path(import)
    assert_response :not_found
    get import_report_path(import, format: :csv)
    assert_response :not_found
    sign_out

    sign_in_as members(:viewer)
    get new_import_path
    assert_response :not_found
    post imports_path, params: { file: uploaded(CONTENT) }
    assert_response :not_found
    sign_out
    get new_import_path
    assert_redirected_to new_session_url
  end

  test "an editor cannot import into a page they may not edit" do
    Sharing.new(members(:owner), pages(:projects)).restrict
    sign_in_as members(:editor)
    get new_import_path(parent_id: pages(:projects).id)
    assert_response :not_found
    post imports_path, params: { parent_id: pages(:projects).id, file: uploaded(CONTENT) }
    assert_response :not_found
  end
end

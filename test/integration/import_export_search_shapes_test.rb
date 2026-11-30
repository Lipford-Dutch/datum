require "test_helper"

# Every parameter of M13's endpoints is one piece of text (or, for an
# import's choices, an object of them): a list or an object in its place
# answers 422 with a sentence and changes nothing. Starting an import twice,
# or once it is done, shows where it is.
class ImportExportSearchShapesTest < ActionDispatch::IntegrationTest
  setup do
    @import = upload_import("Name,Qty\nRoof,1\nGate,2\n", member: members(:editor))
    sign_in_as members(:editor)
  end

  test "a list or an object where text goes is a 422 with a sentence, on every endpoint" do
    requests = {
      "search q" => [ :get, search_path, { q: [ "a" ] } ],
      "search q object" => [ :get, search_path, { q: { a: "b" } } ],
      "search offset" => [ :get, search_path, { q: "roof", offset: [ "1" ] } ],
      "search group" => [ :get, search_path, { q: "roof", group: { a: "pages" } } ],
      "search frame" => [ :get, search_path, { q: "roof", frame: [ "1" ] } ],
      "new import parent" => [ :get, new_import_path, { parent_id: [ "1" ] } ],
      "upload parent" => [ :post, imports_path, { parent_id: { a: "1" }, file: uploaded("Name\nRoof\n") } ],
      "upload file as text" => [ :post, imports_path, { file: "Name\nRoof\n" } ],
      "progress frame" => [ :get, import_path(@import), { frame: [ "progress" ] } ],
      "choices as text" => [ :patch, import_path(@import), { import: "x" } ],
      "header as a list" => [ :patch, import_path(@import), { import: { header: [ "1" ] } } ],
      "primary as an object" => [ :patch, import_path(@import), { import: { primary: { a: "1" } } } ],
      "name as a list" => [ :patch, import_path(@import), { import: { name: [ "x" ] } } ],
      "columns as text" => [ :patch, import_path(@import), { import: { columns: "x" } } ],
      "a column as text" => [ :patch, import_path(@import), { import: { columns: { "0" => "x" } } } ],
      "a column's name as a list" => [ :patch, import_path(@import), { import: { columns: { "0" => { name: [ "x" ] } } } } ],
      "a column that is not one" => [ :patch, import_path(@import), { import: { columns: { "9" => { name: "x" } } } } ]
    }
    requests.each do |what, (verb, path, params)|
      send(verb, path, params: params)
      assert_response :unprocessable_entity, what
      assert_match(/[A-Z].*\./, response.body, "#{what} answers a sentence")
    end
    assert_equal [ "Name", "Qty" ], @import.reload.columns.map { it["name"] }, "nothing was stored"
    assert_equal "jobs", @import.name

    sign_out
    sign_in_as members(:owner)
    get export_download_path, params: { token: [ "x" ] }
    assert_response :unprocessable_entity
  end

  test "starting an import twice, or once it is done, shows where it is and makes one table" do
    post import_start_path(@import)
    assert_redirected_to import_path(@import)
    post import_start_path(@import)
    assert_redirected_to import_path(@import)
    assert_nil flash[:alert]
    assert_equal 1, Page.where(kind: "table", title: "jobs").count

    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "done", @import.reload.state
    post import_start_path(@import)
    assert_redirected_to import_path(@import)
    assert_equal 1, Page.where(kind: "table", title: "jobs").count
    assert_equal 2, @import.table.live_rows.count
  end

  test "several starts at once claim the import once" do
    imports = Array.new(4) { Import.find(@import.id) }
    imports.each(&:start!)
    assert_equal 1, Page.where(kind: "table", title: "jobs").count
    assert_equal 1, BulkTask.where(kind: "import").count
    assert imports.all? { it.state == "queued" }
  end
end

# M14 meets M13: nothing a signed-in member is sent is kept by a browser or
# a proxy, downloads included; each still downloads whole.
class ImportExportSearchCachingTest < ActionDispatch::IntegrationTest
  test "the view's CSV, the import report, the workspace archive and its waiting page are no-store, and download whole" do
    jobs = create_jobs_table
    sign_in_as members(:owner)
    get page_view_export_path(jobs.table, jobs.table.default_view)
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal 3, response.body.lines.size

    import = import_now("Name,Price\nRoof,lots\n", choices: { "columns" => { "1" => { "type" => "number" } } })
    get import_report_path(import, format: :csv)
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_includes response.body, "Price is not a number"

    post exports_path
    path = flash[:link].delete_prefix("http://www.example.com")
    get path
    assert_includes response.headers["Cache-Control"], "no-store", "the waiting page"
    perform_enqueued_jobs(only: WorkspaceExportJob)
    get path
    assert_includes response.headers["Cache-Control"], "no-store", "the one-time archive"
    assert_equal response.headers["Content-Length"].to_i, response.body.bytesize
    assert_nil response.headers["ETag"], "nothing to revalidate against"
  end
end

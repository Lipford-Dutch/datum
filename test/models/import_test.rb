require "test_helper"

# Importing a file into a new table, through Import and its task: the rows go
# through Rows::Write, a refused value is blank and reported, the log shows
# one event, and a cancelled or failed import leaves no table.
class ImportTest < ActiveSupport::TestCase
  CSV_TEXT = <<~CSV
    Name,Price,Zip,Phone,Status,When,Note
    Roof,1200,02134,+1 555 0100,Open,2026-03-04,=SUM(A1:A3)
    Fence,lots,90210,555-0199,Done,2026-03-05,+44 cmd
    Gate,80.5,10001,555 0123,Open,2026-02-30,@mention
    Deck,12,30301,555 0177,Done,2026-03-07,-plain
  CSV

  test "good rows are imported; a refused value is blank and reported by line and field; the rest of its row is kept" do
    import = import_now(CSV_TEXT, choices: { "columns" => { "1" => { "type" => "number" } } })

    assert_equal "done", import.state
    table = import.table
    fields = table.fields.to_a.to_h { [ it.name, it.type ] }
    assert_equal({ "Name" => "text", "Price" => "number", "Zip" => "text", "Phone" => "text", "Status" => "single_select", "When" => "text", "Note" => "text" }, fields,
      "ZIP codes and phone numbers stay text; a column with a day that does not exist is not a date")
    rows = imported(table)
    assert_equal %w[Roof Fence Gate Deck], rows.keys
    assert_equal({ "Price" => "", "Zip" => "90210", "Phone" => "555-0199", "Status" => "Done", "When" => "2026-03-05", "Note" => "+44 cmd" }, rows["Fence"])
    assert_equal "02134", rows["Roof"]["Zip"], "the leading zero is kept"
    assert_equal [ [ 3, "Price", "lots", "Price is not a number: write it like 1234.5 or 1,234.5." ] ], import.report
    assert_equal 1, import.refused_count
    assert_equal 4, import.imported
    assert_includes import.message, "Imported 4 rows into jobs. 1 value was not imported and was left blank"
  end

  test "a cell that looks like a formula is stored as the text it is" do
    import = import_now(CSV_TEXT)
    notes = imported(import.table).transform_values { it["Note"] }
    assert_equal({ "Roof" => "=SUM(A1:A3)", "Fence" => "+44 cmd", "Gate" => "@mention", "Deck" => "-plain" }, notes)
    assert_equal "text", import.table.fields.find_by(name: "Note").type
  end

  test "an ambiguous date format asks, and the rows read the way the member says" do
    import = upload_import("Name,Due\nRoof,03/04/2026\nGate,01/02/2026\n")
    assert_equal [ "Choose how the dates in Due are written: month first or day first." ], import.problems
    assert_raises(Import::Refused) { import.start! }
    assert_nil Page.find_by(kind: "table", title: "jobs"), "nothing was made"

    assert_empty import.change("columns" => { "1" => { "date_format" => "dmy" } })
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal({ "Roof" => { "Due" => "2026-04-03" }, "Gate" => { "Due" => "2026-02-01" } }, imported(import.reload.table))
  end

  test "the header row, the primary field, the table's name and skipped columns are the member's to choose" do
    content = "Jobs for March\nCode,Name,Secret\nA1,Roof,x\nA2,Gate,y\n"
    import = import_now(content, choices: { "header" => "2", "primary" => "1", "name" => "March jobs", "columns" => { "2" => { "skip" => "1" } } })
    table = import.table
    assert_equal "March jobs", table.title
    assert_equal [ "Name", "Code" ], table.fields.map(&:name), "the primary field first; Secret skipped"
    assert_equal({ "Roof" => { "Code" => "A1" }, "Gate" => { "Code" => "A2" } }, imported(table))
  end

  test "a select gets a choice per value, and checkbox, currency and dates are cast by their fields" do
    content = "Name,Paid,Amount,Status,Due\nRoof,yes,$1200,Open,2026-03-04\nGate,no,$80.50,Done,2026-03-05\nDeck,yes,$12,Open,2026-03-06\nShed,no,$9,Done,2026-03-07\n"
    import = import_now(content)
    rows = imported(import.table)
    assert_equal({ "Paid" => "Yes", "Amount" => "$1,200.00", "Status" => "Open", "Due" => "2026-03-04" }, rows["Roof"])
    assert_equal %w[Open Done], import.table.fields.find_by(name: "Status").value_type.choices.map { it["name"] }
  end

  test "an Excel workbook imports its values" do
    content = xlsx([ [ "Name", "Price", "Total" ], [ "Roof", 1200, [ :formula, "B2*2", 2400 ] ], [ "Gate", 80.5, [ :formula, "B3*2", 161 ] ] ])
    import = import_now(content, "jobs.xlsx")
    assert_equal({ "Roof" => { "Price" => "1,200", "Total" => "2,400" }, "Gate" => { "Price" => "80.5", "Total" => "161" } }, imported(import.table))
  end

  test "the change log shows the import as one event, on the table and on each row" do
    import = import_now(CSV_TEXT)
    table = import.table
    entries = Activity.new(table).entries
    assert_equal 1, entries.size, "one entry for the fields added and the import"
    assert_equal "Olive Owner imported 4 rows from jobs.csv", Activity::Sentences.new(table, [ entries.first.record ]).for(entries.first.record)

    roof = table.live_rows.find_by(title: "Roof")
    row_entries = Activity.new(roof).entries
    assert_equal 1, row_entries.size
    assert_equal "Olive Owner imported this row from jobs.csv", Activity::Sentences.new(roof, row_entries.map(&:record)).for(row_entries.first.record)
    assert_operator Change.where(page_id: roof.id).count, :>, 1, "every value is still logged"

    write_values = Rows::Write.new(members(:owner)).update(roof, { table.fields.find_by(name: "Zip").key => "02135" })
    assert write_values.ok?
    assert_equal 2, Activity.new(roof.reload).entries.size, "a later edit is its own entry"
  end

  test "a cancelled import leaves no table, and says so" do
    import = upload_import(CSV_TEXT)
    import.start!
    table_id = import.reload.table_id
    assert Page.exists?(table_id)
    assert import.cancel!
    perform_enqueued_jobs(only: BulkTaskJob)

    import.reload
    assert_equal "cancelled", import.state
    assert_equal "You cancelled the import. The table was removed, so nothing was imported.", import.message
    assert_not Page.exists?(table_id)
    assert_not Page.exists?(parent_id: table_id), "no row is left"
  end

  test "an import cancelled half way through leaves no half table" do
    content = "Name\n" + (1..450).map { "Row #{it}\n" }.join
    import = upload_import(content)
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    work = Import::Run.new(task)
    work.call((0...200).to_a) # the first chunk is in
    assert_equal 200, Page.rows.where(parent_id: import.table_id).count
    import.cancel!
    perform_enqueued_jobs(only: BulkTaskJob)

    assert_equal "cancelled", import.reload.state
    assert_not Page.exists?(import.table_id)
    assert_equal 0, Page.rows.where(parent_id: import.table_id).count
  end

  test "an import that fails for good removes its table and says how far it got" do
    import = upload_import(CSV_TEXT)
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    task.stop

    import.reload
    assert_equal "failed", import.state
    assert_includes import.message, "The table was removed, so nothing was imported."
    assert_not Page.exists?(import.table_id)
  end

  test "a stopped import whose clean-up fails once is cleaned up by the retry (#120)" do
    import = upload_import("Name\n" + (1..600).map { "Row #{it}\n" }.join)
    import.start!
    table_id = import.reload.table_id
    failures = 0
    replacing(Import, :failed, ->(original) { (failures += 1) == 1 ? raise(ActiveRecord::StatementTimeout, "database is locked") : original.call }) do
      replacing(Import::Run, :call, ->(_original) { raise Access::Denied }) { 2.times { perform_enqueued_jobs(only: BulkTaskJob) } } # the job, then its retry
    end
    assert_equal [ 2, "failed" ], [ failures, import.reload.state ]
    assert_not Page.exists?(table_id)
    assert_not BulkTask.exists?(kind: "import")
  end

  test "a stop whose clean-up fails leaves the task to go on, never stopped with the clean-up undone (#120)" do
    import = upload_import(CSV_TEXT)
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    replacing(Import, :failed, ->(_original) { raise "no" }) { assert_raises(RuntimeError) { task.stop } }
    assert_equal "queued", BulkTask.find(task.id).state
    assert Page.exists?(import.table_id)
  end

  test "a table that cannot be removed is left whole when its import stops (#120)" do
    import = upload_import(CSV_TEXT)
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    Import::Run.new(task).call([ 0, 1, 2, 3 ])
    replacing(Fields::Unlink, :call, ->(_original) { raise "no" }) { task.stop }
    assert_equal [ "failed", "stopped" ], [ import.reload.state, task.reload.state ]
    assert_includes import.message, "could not be removed"
    assert_equal 4, Page.rows.where(parent_id: import.table_id).count
  end

  test "a chunk done before a crash is not done again" do
    import = upload_import(CSV_TEXT)
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    Import::Run.new(task).call([ 0, 1, 2, 3 ])
    assert_equal 0, Import::Run.new(task).call([ 0, 1, 2, 3 ]), "a retry carries on from where it got"
    assert_equal 4, Page.rows.where(parent_id: import.table_id).count
  end

  test "a row that cannot be written is reported, and the rest of its chunk is imported" do
    import = upload_import("Name\nRoof\nGate\n")
    import.start!
    task = BulkTask.find(import.reload.bulk_task_id)
    work = Import::Run.new(task)
    writer = work.instance_variable_get(:@writer)
    def writer.create_rows(table, list, **)
      raise "the chunk fails" if list.size > 1

      super
    end
    def writer.create_partial(table, values)
      raise "this row is bad" if values.values.include?("Gate")

      super
    end
    assert_equal 1, work.call([ 0, 1 ])
    assert_equal [ [ 3, "", "", "datum could not import this row." ] ], import.reload.report
  end

  test "only a member who may add a table there can import, and a viewer cannot" do
    assert_raises(Access::Denied) { Import.upload(members(:viewer), parent: nil, file: uploaded(CSV_TEXT)) }
    Sharing.new(members(:owner), pages(:projects)).restrict
    assert_raises(Access::Denied) { Import.upload(members(:editor), parent: pages(:projects), file: uploaded(CSV_TEXT)) }
  end

  test "10,000 rows import through the write path, in chunks" do
    content = "Name,Qty,Code\n" + (1..10_000).map { "Row #{it},#{it},0#{it}\n" }.join
    import = import_now(content)
    assert_equal "done", import.state
    assert_equal 10_000, import.imported
    assert_equal 10_000, import.table.live_rows.count
    assert_equal %w[text number text], import.table.fields.map(&:type)
    assert_equal({ "Qty" => "10,000", "Code" => "010000" }, imported(import.table)["Row 10000"])
  end

  test "more than 10,000 rows is refused, before anything is made" do
    content = "Name\n" + (1..10_001).map { "Row #{it}\n" }.join + (10_003..10_005).map { "Row #{it}\n" }.join
    import = upload_import(content)
    assert_includes import.problems, "The file has more than 10,000 rows. Split it into smaller files."
    assert_raises(Import::Refused) { import.start! }
    assert_nil import.reload.table_id

    import = upload_import(content + "Row 10002\n")
    assert_equal [ "refused", "The file has more than 10,000 rows. Split it into smaller files." ], [ import.state, import.message ], "past what a header could take, the read stops"
    assert_not import.file.attached?, "the refused file is not kept"
  end

  test "the report downloads as CSV with each refused value, neutralised" do
    import = import_now("Name,Price\nRoof,=1+2\nGate,lots\n", choices: { "columns" => { "1" => { "type" => "number" } } })
    lines = CSV.parse(import.report_csv.delete_prefix("\uFEFF"))
    assert_equal [ [ "Line", "Field", "Value", "Problem" ], [ "2", "Price", "'=1+2", "Price is not a number: write it like 1234.5 or 1,234.5." ],
      [ "3", "Price", "lots", "Price is not a number: write it like 1234.5 or 1,234.5." ] ], lines
  end

  test "long values are kept whole in the table, and only their start in the preview and the report" do
    notes = (1..4).map { |i| "note #{i} " + "long " * 3_000 }
    import = upload_import("Name,Notes,Price\n" + notes.each_with_index.map { |note, i| "Job #{i},#{note},#{"free " * 100}\n" }.join)
    assert_operator import.preview.to_json.length, :<, 10_000
    assert_equal "long_text", import.columns.second["type"], "guessed from the whole value"
    assert_empty import.change("columns" => { "2" => { "type" => "number" } })
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal notes.map(&:strip), import.reload.table.live_rows.order(:position).map { it.values[import.table.fields.find_by(name: "Notes").key] }
    assert_equal 4, import.refused_count
    import.report.each { |row| assert_equal 200, row[2].length }
    assert import.report.first[2].start_with?("free free")
  end

  private
    # Runs the block with klass's method replaced; with gets the original, ready to call.
    def replacing(klass, name, with)
      original = klass.instance_method(name)
      klass.define_method(name) { |*args, **options| with.call(-> { original.bind_call(self, *args, **options) }) }
      yield
    ensure
      klass.define_method(name, original)
    end
end

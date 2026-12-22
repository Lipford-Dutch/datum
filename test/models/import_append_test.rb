require "test_helper"

class ImportAppendTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
  end

  test "maps headers by name, casts the first column and leaves existing rows and choices intact" do
    total = add_field(@table, "Total", "formula", { formula: "{Price} * 2" })
    serial = add_field(@table, "Serial", "autonumber")
    before = @jobs.roof.reload.values
    import = upload_import("PRICE,nAme,Status,Total,Serial,Other\n25,Roof,done,1,99,x\nlots,Gate,Lost,2,98,y\n", table: @table)
    assert_equal [ @jobs.price.key, @jobs.name.key, @jobs.status.key, nil, nil, nil ], import.columns.pluck("target")
    [ total, serial, create_jobs_table.price ].each do |field|
      assert_raises(Import::Refused) { import.change(columns: { "3" => { target: field.key } }) }
    end

    assert_empty import.change(add_choices: "0") # B19: unticked, a value that is not a choice is refused
    assert_no_difference [ "Field.count", "Page.where(kind: 'table').count" ] do
      import.start!
      import.start!
      perform_enqueued_jobs(only: BulkTaskJob)
    end
    assert_equal "done", import.reload.state
    assert_equal 2, import.imported
    assert_equal 4, @table.live_rows.count
    assert_equal before, @jobs.roof.reload.values
    added = @table.live_rows.where(title: "Roof").where.not(id: @jobs.roof.id).sole
    assert_equal 50, added.values[total.key]
    assert_equal @jobs.done, added.values[@jobs.status.key]
    assert_equal %w[Open Done], @jobs.status.reload.value_type.choices.pluck("name")
    assert_equal [ [ 3, "Price", "lots" ], [ 3, "Status", "Lost" ] ], import.report.map { it.first(3) }
  end

  test "B19: the preview lists the select values that are not choices yet, and by default the import adds them" do
    tags = add_field(@table, "Tags", "multi_select", { choices: %w[Blue] })
    import = upload_import("Name,Status,Tags\nGate,Lost,\"blue, Red\"\nShed,done,\nDeck,Lost,Red\nPond,On  hold,\n", table: @table)
    assert import.add_choices?
    assert_equal({ @jobs.status.key => [ "Lost", "On hold" ], tags.key => [ "Red" ] }, import.new_choices)
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "done", import.reload.state
    assert_empty import.report
    assert_equal %w[Open Done Lost], @jobs.status.reload.value_type.choices.pluck("name").first(3)
    assert_equal [ "Open", "Done", "Lost", "On hold" ], @jobs.status.value_type.choices.pluck("name")
    assert_equal %w[Blue Red], tags.reload.value_type.choices.pluck("name")
    rows = imported(@table)
    assert_equal [ "Lost", "Done", "Lost", "On hold" ], %w[Gate Shed Deck Pond].map { rows[it]["Status"] }
    assert_equal "Blue, Red", rows["Gate"]["Tags"]
  end

  test "B19: with nothing new to add, there is nothing to list" do
    import = upload_import("Name,Status\nGate,done\n", table: @table)
    assert_equal({}, import.new_choices)
  end

  test "B28: year-first dates are never asked about; dates that read two ways are" do
    add_field(@table, "Due", "date")
    import = upload_import("Name,Due\nGate,2027-01-05\nShed,soon\n", table: @table)
    assert_empty import.problems
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "2027-01-05", imported(@table)["Gate"]["Due"]
    assert_equal [ [ 3, "Due", "soon" ] ], import.reload.report.map { it.first(3) }

    either = upload_import("Name,Due\nGate,01/02/2027\nShed,soon\n", table: @table)
    assert_includes either.problems, "Choose how the dates in Due are written."
    one_way = upload_import("Name,Due\nGate,01/02/2027\nShed,25/02/2027\nPond,soon\n", table: @table)
    assert_empty one_way.problems
    assert_equal "dmy", one_way.columns[1]["date_format"]
  end

  test "a different header rematches columns and a TSV date uses the chosen order" do
    add_field(@table, "Due", "date")
    import = upload_import("Report\nDue\tName\n03/04/2026\tGate\n", "jobs.tsv", table: @table)
    assert_includes import.problems, "Choose at least one field to import."
    assert_includes import.change(header: "2", columns: { "0" => { target: "" } }), "Choose how the dates in Due are written."
    assert_empty import.change(columns: { "0" => { date_format: "dmy" } })
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "2026-04-03", imported(@table)["Gate"]["Due"]
  end

  test "existing person and multi-select fields cast names through the row writer" do
    person = add_field(@table, "Assignee", "person")
    tags = add_field(@table, "Tags", "multi_select", { choices: %w[Blue Green] })
    import = upload_import("Name,Assignee,Tags\nGate,eddie@example.com,\"Blue, Green\"\n", table: @table)
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    row = @table.live_rows.find_by!(title: "Gate")
    assert_equal members(:editor).id, row.values[person.key]
    assert_equal tags.value_type.choices.pluck("id"), row.values[tags.key]
  end

  test "a workbook with repeated headers requires skipping or remapping one" do
    import = upload_import(xlsx([ %w[Name NAME Price], [ "Gate", "ignore", 42 ] ]), "jobs.xlsx", table: @table)
    assert_raises(Import::Refused) { import.start! }
    assert_empty import.change(columns: { "1" => { target: "" } })
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "$42.00", imported(@table)["Gate"]["Price"]
  end

  test "cancelling an append keeps completed chunks and the original rows" do
    import = upload_import("Name\n" + "Gate\n" * (BulkTask::CHUNK + 1), table: @table)
    import.start!
    task = BulkTask.find(import.bulk_task_id)
    Import::Run.new(task).call(task.items.first(BulkTask::CHUNK))
    import.cancel!
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "cancelled", import.reload.state
    assert_includes import.summary, "#{BulkTask::CHUNK} rows were added"
    assert_equal 2 + BulkTask::CHUNK, @table.reload.live_rows.count
  end

  test "a deleted field blocks starting and stops a queued append safely" do
    first = upload_import("Name,Price\nGate,2\n", table: @table)
    second = upload_import("Name,Price\nGate,2\n", table: @table)
    first.start!
    assert Fields::Shape.new(members(:owner), @table).delete(@jobs.price).ok?
    assert_raises(Import::Refused) { second.start! }
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "failed", first.reload.state
    assert_equal 2, @table.reload.live_rows.count
  end

  test "losing edit access after starting stops the task without removing the table" do
    import = upload_import("Name\nGate\n", table: @table, member: members(:editor))
    import.start!
    Sharing.new(members(:owner), @table).restrict
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal "failed", import.reload.state
    assert_equal 2, @table.reload.live_rows.count
  end
end

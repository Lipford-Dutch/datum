require "test_helper"

class Rows::BulkActionsTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @owner = members(:owner)
    @editor = members(:editor)
    @viewer = members(:viewer)
    @twice = add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
    @paid = add_field(@jobs.table, "Paid", "checkbox")
    @files = add_field(@jobs.table, "Files", "attachment")
  end

  test "bulk_update sets an editable field, logs changes, recalculates formulas, and records undo" do
    undo = {}
    result = Rows::Write.new(@editor).bulk_update(@jobs.table, [ @jobs.roof.id, @jobs.fence.id ], @jobs.price.key, "100", undo: undo)

    assert result.ok?, result.problems.join(" ")
    assert_equal 2, result.changed
    assert_equal 100, @jobs.roof.reload.values[@jobs.price.key]
    assert_equal 100, @jobs.fence.reload.values[@jobs.price.key]
    assert_equal 200, @jobs.roof.values[@twice.key]
    assert_equal 200, @jobs.fence.values[@twice.key]
    assert_equal({ @jobs.price.key => [ 1200, 100 ] }, undo[@jobs.roof.id])
    assert_equal({ @jobs.price.key => [ 450.5, 100 ] }, undo[@jobs.fence.id])
    assert_equal 2, Change.where(page_id: [ @jobs.roof.id, @jobs.fence.id ], field_key: @jobs.price.key, member: @editor).count
  end

  test "bulk_update clears a field when value is nil and updates title when editing primary field" do
    result = Rows::Write.new(@editor).bulk_update(@jobs.table, [ @jobs.roof.id, @jobs.fence.id ], @jobs.price.key, nil)
    assert result.ok?
    assert_equal 2, result.changed
    assert_nil @jobs.roof.reload.values[@jobs.price.key]
    assert_nil @jobs.fence.reload.values[@jobs.price.key]

    title_result = Rows::Write.new(@editor).bulk_update(@jobs.table, [ @jobs.roof.id ], @jobs.name.key, "Renamed Roof")
    assert title_result.ok?
    assert_equal "Renamed Roof", @jobs.roof.reload.title
  end

  test "bulk_update refuses system, computed, unsupported, unknown fields and invalid values" do
    writer = Rows::Write.new(@editor)

    refused_formula = writer.bulk_update(@jobs.table, [ @jobs.roof.id ], @twice.key, "50")
    assert_not refused_formula.ok?
    assert_match(/cannot be changed/, refused_formula.problems.first)

    refused_files = writer.bulk_update(@jobs.table, [ @jobs.roof.id ], @files.key, "x")
    assert_not refused_files.ok?
    assert_match(/cannot be bulk edited/, refused_files.problems.first)

    refused_unknown = writer.bulk_update(@jobs.table, [ @jobs.roof.id ], "f999", "x")
    assert_not refused_unknown.ok?

    refused_value = writer.bulk_update(@jobs.table, [ @jobs.roof.id ], @jobs.price.key, "not-a-number")
    assert_not refused_value.ok?
    assert_equal 1200, @jobs.roof.reload.values[@jobs.price.key]
  end

  test "bulk_trash and bulk_restore move rows to and from the trash" do
    ids = Rows::Write.new(@editor).bulk_trash(@jobs.table, [ @jobs.roof.id, @jobs.fence.id ])
    assert_equal [ @jobs.roof.id, @jobs.fence.id ].sort, ids.sort
    assert @jobs.roof.reload.trashed?
    assert @jobs.fence.reload.trashed?

    restored = Rows::Write.new(@editor).bulk_restore(@jobs.table, ids)
    assert_equal ids.sort, restored.sort
    assert_not @jobs.roof.reload.trashed?
    assert_not @jobs.fence.reload.trashed?
  end

  test "viewer is denied bulk_update, bulk_trash, and bulk_restore" do
    writer = Rows::Write.new(@viewer)
    assert_raises(Access::Denied) { writer.bulk_update(@jobs.table, [ @jobs.roof.id ], @jobs.price.key, "10") }
    assert_raises(Access::Denied) { writer.bulk_trash(@jobs.table, [ @jobs.roof.id ]) }
    assert_raises(Access::Denied) { writer.bulk_restore(@jobs.table, [ @jobs.roof.id ]) }
  end

  test "BulkTask runners for bulk_edit and bulk_trash process chunks" do
    edit_task = BulkTask.create!(kind: "bulk_edit", table: @jobs.table, member: @editor,
      items: [ @jobs.roof.id, @jobs.fence.id ], options: { "field" => @paid.key, "value" => true }, total: 2)
    assert_equal 2, Rows::BulkEdit.new(edit_task).call([ @jobs.roof.id, @jobs.fence.id ])
    assert_equal true, @jobs.roof.reload.values[@paid.key]
    assert_equal true, @jobs.fence.reload.values[@paid.key]

    trash_task = BulkTask.create!(kind: "bulk_trash", table: @jobs.table, member: @editor,
      items: [ @jobs.roof.id, @jobs.fence.id ], total: 2)
    assert_equal 2, Rows::BulkTrash.new(trash_task).call([ @jobs.roof.id, @jobs.fence.id ])
    assert @jobs.roof.reload.trashed?
    assert @jobs.fence.reload.trashed?
  end
end

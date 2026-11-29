require "test_helper"

# The one write path for rows: access, validation, the merge, the change log,
# the system fields and the broadcast.
class RowsWriteTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @jobs = create_jobs_table
    @write = Rows::Write.new(members(:editor))
  end

  test "two writes to different fields of one row, from the same stale read, both survive" do
    stale_one = Page.find(@jobs.roof.id)
    stale_two = Page.find(@jobs.roof.id)

    assert @write.update(stale_one, { @jobs.price.key => "1500" }).ok?
    assert Rows::Write.new(members(:owner)).update(stale_two, { @jobs.status.key => "Done" }).ok?

    values = Page.find(@jobs.roof.id).values
    assert_equal 1500, values[@jobs.price.key]
    assert_equal @jobs.done, values[@jobs.status.key]
    assert_equal "Roof", values[@jobs.name.key]
  end

  test "a write that changes nothing records no change; one that changes two fields records two" do
    assert_no_difference -> { Change.count } do
      result = @write.update(@jobs.roof, { @jobs.price.key => "1,200.00", @jobs.status.key => "open" })
      assert result.ok?
      assert_empty result.changed
    end

    assert_difference -> { Change.count }, 2 do
      @write.update(@jobs.roof, { @jobs.price.key => "99", @jobs.status.key => "Done", @jobs.name.key => "Roof" })
    end
    changes = Change.where(page: @jobs.roof).order(:id).last(2)
    assert_equal [ @jobs.price.key, @jobs.status.key ], changes.map(&:field_key)
    assert_equal [ [ 1200, 99 ], [ @jobs.open, @jobs.done ] ], changes.map { [ it.old_value, it.new_value ] }
    assert_equal [ members(:editor) ], changes.map(&:member).uniq
  end

  test "every problem comes back at once, naming its field, and nothing is written" do
    before = Page.find(@jobs.roof.id).values
    result = @write.update(@jobs.roof, { @jobs.price.key => "lots", @jobs.status.key => "Maybe", @jobs.name.key => "New" })

    assert_equal [ "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.", "Status has no choice called Maybe." ], result.problems
    assert_empty result.changed
    assert_equal before, Page.find(@jobs.roof.id).values
  end

  test "a blank value removes its key" do
    @write.update(@jobs.roof, { @jobs.price.key => "" })
    refute Page.find(@jobs.roof.id).values.key?(@jobs.price.key)
    assert_nil Change.where(page: @jobs.roof).last.new_value
  end

  test "the primary field is the row's title, kept in step" do
    @write.update(@jobs.roof, { @jobs.name.key => "  New roof  " })
    assert_equal "New roof", @jobs.roof.reload.title
    @write.update(@jobs.roof, { @jobs.name.key => "" })
    assert_equal "", @jobs.roof.reload.title
    assert_equal "Untitled", @jobs.roof.name
  end

  test "a field that is not on the table is refused" do
    other = create_jobs_table.price
    assert_equal [ "There is no field #{other.key} in this table." ], @write.update(@jobs.roof, { other.key => "1" }).problems
  end

  test "with what the member saw, an untouched field is left alone and a changed one that moved on is a conflict" do
    seen = @jobs.roof.values
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => "Done" })

    # The form sends every field; only the price was changed by this member.
    result = @write.update(@jobs.roof, { @jobs.price.key => "10", @jobs.status.key => @jobs.open }, expected: seen)
    assert result.ok?
    assert_equal [ @jobs.price.key ], result.changed.keys
    assert_equal @jobs.done, Page.find(@jobs.roof.id).values[@jobs.status.key], "the other member's change stays"

    seen = Page.find(@jobs.roof.id).values
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "5" })
    result = @write.update(@jobs.roof, { @jobs.price.key => "7" }, expected: seen)
    assert result.conflict
    assert_equal [ "Someone else changed Price while you were editing. Reload to see their change." ], result.problems
    assert_equal 5, Page.find(@jobs.roof.id).values[@jobs.price.key]
    assert @write.update(@jobs.roof, { @jobs.price.key => "5" }, expected: seen).ok?, "the same change as theirs is no conflict"
  end

  test "with what the member saw, a field they left as shown is not written, even when it would not read back the same" do
    @jobs.price.update!(options: @jobs.price.options.merge("decimals" => 3))
    @write.update(@jobs.roof, { @jobs.price.key => "1.234" })
    @jobs.price.update!(options: @jobs.price.options.merge("decimals" => 2))
    due = add_field(@jobs.table, "Due", "date", { include_time: true })
    @write.update(@jobs.roof, { due.key => "2026-11-29T14:02:37Z" })
    seen = Page.find(@jobs.roof.id).values
    fields = @jobs.table.fields.reload
    shown = fields.to_h { [ it.key, it.value_type.input(seen[it.key]) ] }
    assert_equal "1.23", shown[@jobs.price.key], "the form shows the price at today's two places"

    assert_no_difference -> { Change.count } do
      result = @write.update(@jobs.roof, shown, expected: seen)
      assert result.ok?, result.problems.to_sentence
      assert_empty result.changed
    end
    assert_equal [ 1.234, "2026-11-29T14:02:37Z" ], Page.find(@jobs.roof.id).values.values_at(@jobs.price.key, due.key)
  end

  test "values and expected values of the wrong shape are refused with a sentence" do
    assert_equal [ "Values must be an object of field keys and values." ], @write.update(@jobs.roof, "f2").problems
    assert_equal [ "Values must be an object of field keys and values." ], @write.create(@jobs.table, [ 1 ]).problems
    assert_equal [ "Expected values must be an object of field keys and values." ], @write.update(@jobs.roof, {}, expected: [ 1 ]).problems
  end

  test "a viewer, a former member and nobody may not write" do
    [ members(:viewer), members(:former), nil ].each do |member|
      write = Rows::Write.new(member)
      assert_raises(Access::Denied) { write.create(@jobs.table, {}) }
      assert_raises(Access::Denied) { write.update(@jobs.roof, { @jobs.price.key => "1" }) }
      assert_raises(Access::Denied) { write.trash(@jobs.roof) }
      assert_raises(Access::Denied) { write.move(@jobs.roof) }
    end
    assert_equal 1200, Page.find(@jobs.roof.id).values[@jobs.price.key]
  end

  test "rows of a table in the trash cannot be written" do
    @jobs.table.trash
    assert_raises(Access::Denied) { @write.update(@jobs.roof.reload, { @jobs.price.key => "1" }) }
    assert_raises(Access::Denied) { @write.create(@jobs.table.reload, {}) }
  end

  test "a new row goes last, with its values logged and its autonumber set" do
    number = add_field(@jobs.table, "No", "autonumber")
    assert_equal [ 1, 2 ], [ @jobs.roof, @jobs.fence ].map { Page.find(it.id).values[number.key] }, "existing rows are numbered"

    result = @write.create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "80" })
    assert_equal "Gate", result.row.title
    assert_equal 2, result.row.position
    assert_equal 3, result.row.values[number.key]
    assert_equal({ @jobs.name.key => "Gate", @jobs.price.key => 80, number.key => 3 }, result.changed)
    assert_equal [ @jobs.name.key, @jobs.price.key, number.key ].sort, Change.where(page: result.row).pluck(:field_key).sort
  end

  test "trashing, restoring and moving rows" do
    gate = @write.create(@jobs.table, { @jobs.name.key => "Gate" }).row
    @write.move(gate, before: @jobs.roof)
    assert_equal %w[Gate Roof Fence], @jobs.table.live_rows.ordered.map(&:title)
    @write.move(gate)
    assert_equal %w[Roof Fence Gate], @jobs.table.live_rows.ordered.map(&:title)
    @write.move(@jobs.roof, before: @jobs.fence)
    assert_equal %w[Roof Fence Gate], @jobs.table.live_rows.ordered.map(&:title)

    @write.trash(@jobs.fence)
    assert_equal %w[Roof Gate], @jobs.table.live_rows.ordered.map(&:title)
    assert @write.restore(@jobs.fence.reload).ok?
    assert_equal %w[Roof Fence Gate], @jobs.table.live_rows.ordered.map(&:title)
  end

  test "a row cannot be restored while its table is in the trash" do
    @write.trash(@jobs.fence)
    @jobs.table.trash
    result = @write.restore(@jobs.fence.reload)
    assert_equal [ "Restore the table Jobs first: this row belongs to it." ], result.problems
    assert @jobs.fence.reload.trashed?
  end

  test "after commit, a small signal goes out on the table's stream" do
    stream = Rows::Write.stream(@jobs.table)
    assert_broadcast_on(stream, { event: "changed", row: @jobs.roof.id, changed: { @jobs.price.key => 75.5 }, by: members(:editor).id }) do
      @write.update(@jobs.roof, { @jobs.price.key => "75.50" })
    end
    assert_no_broadcasts(stream) { @write.update(@jobs.roof, { @jobs.price.key => "75.5" }) }
    assert_no_broadcasts(stream) { @write.update(@jobs.roof, { @jobs.price.key => "much" }) }
    assert_broadcasts(stream, 1) { @write.create(@jobs.table, {}) }
  end

  test "nothing is broadcast when the transaction around the write rolls back" do
    stream = Rows::Write.stream(@jobs.table)
    assert_no_broadcasts(stream) do
      Page.transaction(requires_new: true) do
        @write.update(@jobs.roof, { @jobs.price.key => "1" })
        raise ActiveRecord::Rollback
      end
    end
  end
end

require "test_helper"

# Many cells at once: one transaction per row through Rows::Write, each
# refused value reported with its row and field while the rest save.
class RowsBatchTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @gate = Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gate").row
  end

  test "a 3 by 3 paste with one bad value saves the other 8 and reports the one" do
    k = [ @jobs.name, @jobs.price, @jobs.status ].map(&:key)
    result = Rows::Batch.new(members(:editor), @jobs.table).call(rows: [
      { "id" => @jobs.roof.id, "values" => { k[0] => "Roof 2", k[1] => "10", k[2] => "Done" } },
      { "id" => @jobs.fence.id, "values" => { k[0] => "Fence 2", k[1] => "lots", k[2] => "Open" } },
      { "id" => @gate.id, "values" => { k[0] => "Gate 2", k[1] => "$30.50", k[2] => "done" } }
    ])

    assert result.ok?
    assert_equal 8, result.saved
    assert_equal [ { row: @jobs.fence.id, field: k[1], message: "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." } ], result.refused
    assert_equal [ "Roof 2", 10, @jobs.done ], @jobs.roof.reload.values.values_at(*k)
    assert_equal [ "Fence 2", 450.5, @jobs.open ], @jobs.fence.reload.values.values_at(*k)
    assert_equal [ "Gate 2", 30.5, @jobs.done ], @gate.reload.values.values_at(*k)
    assert_equal 1, Change.where(page: @jobs.fence, field_key: k[2], member: members(:editor)).count, "the good values of a row with a bad one are logged"
  end

  test "rows past the last are added; a system field and a row of another table are refused per cell" do
    number = add_field(@jobs.table, "Number", "autonumber")
    other = create_jobs_table(parent: pages(:handbook))
    result = Rows::Batch.new(members(:editor), @jobs.table).call(
      rows: [ { "id" => other.roof.id, "values" => { @jobs.name.key => "Mine" } },
              { "id" => @gate.id, "values" => { number.key => "7", @jobs.price.key => "5" } } ],
      add: [ { "values" => { @jobs.name.key => "Shed", @jobs.price.key => "12" } } ])

    assert_equal [ "This row is no longer in the table.", "Number is set by datum and cannot be changed." ], result.refused.map { it[:message] }
    assert_equal [ "Shed" ], result.added.map(&:title)
    assert_equal 12, result.added.first.values[@jobs.price.key]
    assert_equal [ 5, 3 ], @gate.reload.values.values_at(@jobs.price.key, number.key)
    assert_equal "Roof", other.roof.reload.title
  end

  test "adding many rows takes a few statements per chunk, not a dozen per row" do
    number = add_field(@jobs.table, "Number", "autonumber")
    statements = 0
    counter = ->(*, payload) { statements += 1 unless payload[:name] == "SCHEMA" }
    results = ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      Rows::Write.new(members(:editor)).create_rows(@jobs.table, 450.times.map { { @jobs.name.key => "Row #{it}", @jobs.price.key => it.to_s } } + [ { @jobs.price.key => "lots" } ])
    end

    assert_operator statements, :<, 65, "450 rows in 3 chunks"
    assert_equal [ true ] * 450 + [ false ], results.map(&:ok?)
    assert_equal [ "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." ], results.last.problems
    rows = @jobs.table.live_rows.ordered.to_a.last(450)
    assert_equal [ "Row 0", 0, 4 ], [ rows.first.title, rows.first.values[@jobs.price.key], rows.first.value(number) ]
    assert_equal [ "Row 449", 449, 453 ], [ rows.last.title, rows.last.values[@jobs.price.key], rows.last.value(number) ]
    assert_equal 450 * 3, Change.where(page_id: rows.map(&:id)).count
  end

  test "clearing many rows blanks only those values, through the write path, logged" do
    write = Rows::Write.new(members(:editor))
    count = write.clear(@jobs.table, [ @jobs.roof.id, @jobs.fence.id, @gate.id ], [ @jobs.price.key, @jobs.name.key, "f999" ])
    assert_equal 5, count, "two prices and three names"
    assert_equal [ {}, "" ], [ @jobs.roof.reload.values.slice(@jobs.price.key, @jobs.name.key), @jobs.roof.title ]
    assert_equal @jobs.open, @jobs.roof.value(@jobs.status)
    assert_equal [ 1200, nil ], Change.where(page: @jobs.roof, field_key: @jobs.price.key).order(:id).last.then { [ it.old_value, it.new_value ] }
    assert_raises(Access::Denied) { Rows::Write.new(members(:viewer)).clear(@jobs.table, [ @gate.id ], [ @jobs.price.key ]) }
  end

  test "a batch of the wrong shape or size is refused whole" do
    batch = Rows::Batch.new(members(:editor), @jobs.table)
    assert_equal [ "Rows must be a list of objects, each with an id and values." ], batch.call(rows: [ "x" ]).problems
    too_many = Array.new(Rows::Batch::MAXIMUM_ROWS + 1) { { "values" => {} } }
    assert_equal [ "A batch can change at most 500 rows." ], batch.call(add: too_many).problems
    assert_equal 3, @jobs.table.live_rows.count
  end

  test "a paste that adds rows records their ids for undo, which trashes them, and redo restores them" do
    price = @jobs.price.key
    undo = {}
    result = Rows::Batch.new(members(:editor), @jobs.table).call(
      rows: [ { "id" => @gate.id, "values" => { price => "7" } } ],
      add: [ { "values" => { @jobs.name.key => "Shed", price => "12" } }, { "values" => { price => "lots" } } ], undo: undo)
    added = result.added.map(&:id)

    assert_equal 2, added.size, "a row whose values were all refused is still added"
    assert_equal({ @gate.id => { price => [ nil, 7 ] }, "added" => added }, undo)

    batch = Rows::Batch.new(members(:editor), @jobs.table)
    undone = batch.call(rows: [ { "id" => @gate.id, "values" => { price => nil }, "expected" => { price => 7 } } ] +
      added.map { { "id" => it, "values" => {}, "expected" => {}, "trash" => true } })
    assert undone.ok?
    assert_nil @gate.reload.values[price]
    assert_equal [ @jobs.roof.id, @jobs.fence.id, @gate.id ].sort, @jobs.table.live_rows.pluck(:id).sort
    assert Page.where(id: added).all?(&:trashed_at)

    redone = batch.call(rows: [ { "id" => @gate.id, "values" => { price => 7 }, "expected" => { price => nil } } ] +
      added.map { { "id" => it, "values" => {}, "expected" => {}, "restore" => true } })
    assert redone.ok?
    assert_equal 5, @jobs.table.live_rows.count, "undo then redo leaves no duplicates"
    assert_equal [ "Shed", 12 ], Page.find(added.first).then { [ it.title, it.values[price] ] }
  end

  test "an undo that meets a changed cell trashes none of the added rows" do
    price = @jobs.price.key
    shed = Rows::Write.new(members(:editor)).create(@jobs.table, @jobs.name.key => "Shed").row
    Rows::Write.new(members(:owner)).update(@gate, { price => 9 })

    assert_raises(Rows::Batch::ReplayError) do
      Rows::Batch.new(members(:editor), @jobs.table).call(rows: [
        { "id" => shed.id, "values" => {}, "expected" => {}, "trash" => true },
        { "id" => @gate.id, "values" => { price => nil }, "expected" => { price => 7 } } ])
    end
    assert_nil shed.reload.trashed_at
    assert_equal 9, @gate.reload.values[price]
  end

  test "a viewer's batch is refused" do
    assert_raises(Access::Denied) do
      Rows::Batch.new(members(:viewer), @jobs.table).call(rows: [ { "id" => @gate.id, "values" => { @jobs.price.key => "1" } } ])
    end
  end
end

require "test_helper"

# Changing a table's shape, through Fields::Shape: each change is refused for
# a viewer, logged on the table, and moves values only through Rows::Write.
class FieldsShapeTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @shape = Fields::Shape.new(members(:editor), @jobs.table)
  end

  test "a new table has its primary field, which cannot be deleted, retyped or moved" do
    table = Page.add_table(created_by: members(:owner))
    primary = table.fields.sole
    assert primary.primary?
    assert_equal [ "Name", "text" ], [ primary.name, primary.type ]

    shape = Fields::Shape.new(members(:owner), table)
    assert_equal [ "The primary field cannot be deleted: its value is each row's title." ], shape.delete(primary).problems
    assert_equal [ "The primary field is always text: its value is each row's title." ], shape.retype(primary, type: "number").problems
    assert_equal [ "The primary field is always first." ], shape.move(primary).problems
    assert shape.rename(primary, "Job").ok?
  end

  test "field names are unique in a table, ignoring capitals" do
    assert_equal [ "This table already has a field called PRICE." ], @shape.add(name: "PRICE", type: "text").problems
    assert_equal [ "This table already has a field called status." ], @shape.rename(@jobs.price, "status").problems
    assert_equal [ "Name is needed." ], @shape.add(name: "  ", type: "text").problems
    assert @shape.rename(@jobs.price, "price").ok?, "a field may change the capitals of its own name"
  end

  test "keys are generated and never reused after a field is deleted" do
    notes = @shape.add(name: "Notes", type: "text").field
    assert_match Field::KEY_FORMAT, notes.key
    @shape.delete(notes)
    again = @shape.add(name: "Notes", type: "text").field
    refute_equal notes.key, again.key
    assert_operator again.key.delete_prefix("f").to_i, :>, notes.key.delete_prefix("f").to_i
  end

  test "renaming a field touches no row" do
    assert_no_changes -> { Page.where(id: [ @jobs.roof, @jobs.fence ]).pluck(:vals, :updated_at) } do
      @shape.rename(@jobs.price, "Cost")
    end
    change = Change.where(page: @jobs.table).last
    assert_equal [ "Price", "Cost" ], [ change.old_value["name"], change.new_value["name"] ]
  end

  test "renaming a select choice changes no row; removing one takes it out of every row" do
    open, done = @jobs.open, @jobs.done
    assert_no_changes -> { Page.where(id: [ @jobs.roof, @jobs.fence ]).pluck(:vals, :updated_at) } do
      assert @shape.update_choices(@jobs.status, [ { "id" => open, "name" => "To do" }, { "id" => done, "name" => "Done" } ]).ok?
    end
    assert_equal "To do", @jobs.status.value_type.format(Page.find(@jobs.roof.id).values[@jobs.status.key])

    @shape.update_choices(@jobs.status, [ { "id" => open, "name" => "To do" }, "Waiting" ])
    assert_nil Page.find(@jobs.fence.id).values[@jobs.status.key], "Done is gone"
    assert_equal open, Page.find(@jobs.roof.id).values[@jobs.status.key]
    ids = @jobs.status.reload.value_type.choices.map { it["id"] }
    assert_equal open, ids.first
    assert ids.all? { it.match?(Field::Types::Choices::ID_FORMAT) }
    refute_includes ids, done, "a new choice never reuses an id"
    assert_equal done, Change.where(page: @jobs.fence, field_key: @jobs.status.key).last.old_value
  end

  test "deleting a field removes its key from every row, trashed rows too, and logs each value" do
    gone = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.price.key => "3" }).row
    Rows::Write.new(members(:owner)).trash(gone)

    assert_difference -> { Change.count }, 4 do # three rows with a price, and the field itself
      assert @shape.delete(@jobs.price).ok?
    end
    assert Page.where(parent: @jobs.table).all? { !it.values.key?(@jobs.price.key) }
    assert_equal [ 1200, 450.5, 3 ].sort, Change.where(field_key: @jobs.price.key, new_value: nil).where.not(page: @jobs.table).map(&:old_value).sort
    assert_equal "Price", Change.where(page: @jobs.table, field_key: @jobs.price.key).last.old_value["name"]
    refute Field.exists?(@jobs.price.id)
  end

  test "retyping reports how many values will not convert before changing anything" do
    notes = @shape.add(name: "Notes", type: "text").field
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { notes.key => "12" })
    write.update(@jobs.fence, { notes.key => "a dozen" })

    preview = nil
    assert_no_changes -> { [ notes.reload.type, Page.where(parent: @jobs.table).pluck(:vals) ] } do
      preview = @shape.preview_retype(notes, type: "number")
    end
    assert_equal [ 2, 1 ], [ preview.with_value, preview.will_not_convert ]

    assert_difference -> { Change.count }, 3 do # two values and the field
      assert @shape.retype(notes, type: "number").ok?
    end
    assert_equal "number", notes.reload.type
    assert_equal 12, Page.find(@jobs.roof.id).values[notes.key]
    refute Page.find(@jobs.fence.id).values.key?(notes.key)
    assert_equal "a dozen", Change.where(page: @jobs.fence, field_key: notes.key).last.old_value
  end

  test "retyping text to a select makes a choice per value; a select keeps its choices" do
    write = Rows::Write.new(members(:owner))
    crew = @shape.add(name: "Crew", type: "text").field
    write.update(@jobs.roof, { crew.key => "North" })
    write.update(@jobs.fence, { crew.key => "south" })

    @shape.retype(crew, type: "single_select")
    assert_equal %w[North south], crew.reload.value_type.choices.map { it["name"] }
    assert_equal "south", crew.value_type.format(Page.find(@jobs.fence.id).values[crew.key])

    assert_equal 0, @shape.preview_retype(@jobs.status, type: "multi_select").will_not_convert
    @shape.retype(@jobs.status, type: "multi_select")
    assert_equal [ @jobs.open ], Page.find(@jobs.roof.id).values[@jobs.status.key]
  end

  test "retyping text that looks like choice ids keeps each row's own value" do
    code = @shape.add(name: "Code", type: "text").field
    write = Rows::Write.new(members(:owner))
    gate = write.create(@jobs.table, {}).row
    { @jobs.roof => "c2", @jobs.fence => "c1", gate => "c3" }.each { |row, text| write.update(row, { code.key => text }) }

    assert_equal 0, @shape.preview_retype(code, type: "single_select").will_not_convert
    @shape.retype(code, type: "single_select")
    type = code.reload.value_type
    assert_equal %w[c2 c1 c3], [ @jobs.roof, @jobs.fence, gate ].map { type.format(Page.find(it.id).values[code.key]) }
  end

  test "retyping numbers to text, and dates with and without a time" do
    due = @shape.add(name: "Due", type: "date", options: { include_time: true }).field
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-29T14:02" })

    @shape.retype(@jobs.price, type: "text")
    assert_equal "1200.00", Page.find(@jobs.roof.id).values[@jobs.price.key]
    @shape.retype(due, type: "date", options: { include_time: false })
    assert_equal "2026-11-29", Page.find(@jobs.roof.id).values[due.key]
  end

  test "moving fields keeps the primary field first" do
    @shape.move(@jobs.status, before: @jobs.price)
    assert_equal %w[Name Status Price], @jobs.table.fields.reload.map(&:name)
    @shape.move(@jobs.status, before: @jobs.name)
    assert_equal %w[Name Status Price], @jobs.table.fields.reload.map(&:name)
    @shape.move(@jobs.status)
    assert_equal %w[Name Price Status], @jobs.table.fields.reload.map(&:name)
  end

  test "a move of a field read before another move landed logs where it was" do
    notes = @shape.add(name: "Notes", type: "text").field
    stale = Field.find(notes.id) # read at position 3
    @shape.move(Field.find(notes.id), before: @jobs.status) # now at 2

    @shape.move(stale, before: @jobs.price)

    assert_equal %w[Name Notes Price Status], @jobs.table.fields.reload.map(&:name)
    assert_equal({ "position" => 2 }, Change.where(page: @jobs.table, field_key: notes.key).last.old_value)
  end

  test "adding a choice touches no other choice, so two members adding at once both keep theirs" do
    stale_one = Field.find(@jobs.status.id)
    stale_two = Field.find(@jobs.status.id)
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => "Done" })

    first = Fields::Shape.new(members(:owner), @jobs.table).add_choice(stale_one, "Waiting")
    second = Fields::Shape.new(members(:editor), @jobs.table).add_choice(stale_two, "Ordered")
    assert_equal [ "Waiting", "Ordered" ], [ first.choice["name"], second.choice["name"] ]
    assert_equal %w[Open Done Waiting Ordered], @jobs.status.reload.value_type.choices.map { it["name"] }
    assert_equal @jobs.done, @jobs.roof.reload.value(@jobs.status)

    again = Fields::Shape.new(members(:owner), @jobs.table).add_choice(stale_one, " waiting ")
    assert_equal first.choice, again.choice
    assert_equal 4, @jobs.status.reload.value_type.choices.size
  end

  test "a choices form left open keeps a choice someone added since; only what it showed and left out is removed" do
    open, done = @jobs.status.value_type.choices.map { it["id"] }
    Fields::Shape.new(members(:editor), @jobs.table).add_choice(@jobs.status, "Waiting")
    result = @shape.update_choices(@jobs.status, [ { "id" => open, "name" => "To do" } ], shown: [ open, done ])
    assert result.ok?
    assert_equal [ "To do", "Waiting" ], @jobs.status.reload.value_type.choices.map { it["name"] }
    assert_nil @jobs.fence.reload.value(@jobs.status), "the choice the form removed is taken out of its rows"
  end

  test "a viewer may not change a table's shape" do
    shape = Fields::Shape.new(members(:viewer), @jobs.table)
    assert_raises(Access::Denied) { shape.add(name: "Notes", type: "text") }
    assert_raises(Access::Denied) { shape.rename(@jobs.price, "Cost") }
    assert_raises(Access::Denied) { shape.move(@jobs.price) }
    assert_raises(Access::Denied) { shape.delete(@jobs.price) }
    assert_raises(Access::Denied) { shape.preview_retype(@jobs.price, type: "text") }
    assert_raises(Access::Denied) { shape.retype(@jobs.price, type: "text") }
    assert_raises(Access::Denied) { shape.update_choices(@jobs.status, %w[A]) }
    assert_equal %w[Name Price Status], @jobs.table.fields.reload.map(&:name)
  end
end

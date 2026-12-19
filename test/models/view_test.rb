require "test_helper"

# A view holds only what Rows::Query can answer, and stays valid when the
# table's fields change under it.
class ViewTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @view = @jobs.table.views.sole
  end

  test "a new table has one grid view called All rows" do
    assert_equal [ [ "All rows", "grid" ] ], @jobs.table.views.map { [ it.name, it.layout ] }
    assert_equal 1, @view.frozen_fields
    assert_equal "compact", @view.row_height
  end

  test "row_height accepts compact, medium and tall and refuses other values" do
    %w[compact medium tall].each do |height|
      assert Views::Edit.new(members(:owner), @jobs.table).update(@view, "row_height" => height).ok?
      assert_equal height, @view.reload.row_height
      assert_equal height, @view.as_json[:row_height]
    end

    result = Views::Edit.new(members(:owner), @jobs.table).update(@view, "row_height" => "giant")
    refute result.ok?
    assert_equal "tall", @view.reload.row_height
  end

  test "a filter with an operator its field type does not declare is refused, with a sentence" do
    @view.filters = [ { field: @jobs.price.key, op: "contains", value: "1" } ]
    refute @view.valid?
    assert_equal [ "Price cannot be filtered with \"contains\". It takes: =, !=, <, <=, >, >=, is_empty, is_not_empty." ], @view.errors.full_messages

    @view.filters = [ { field: "f999", op: "is", value: "1" } ]
    refute @view.valid?
    assert_equal [ "This table has no field \"f999\"." ], @view.errors.full_messages

    @view.filters = [ { field: @jobs.price.key, op: ">", value: "100" } ]
    assert @view.valid?
  end

  test "sorts and grouping are checked the same way" do
    tags = add_field(@jobs.table, "Tags", "multi_select", { choices: %w[Red] })
    @view.sorts = [ { field: tags.key, direction: "asc" } ]
    @view.group_by = { field: tags.key }
    refute @view.valid?
    assert_equal [ "Tags cannot be sorted.", "Rows cannot be grouped by Tags." ], @view.errors.full_messages

    @view.sorts = [ { field: @jobs.price.key, direction: "sideways" } ]
    @view.group_by = { field: @jobs.status.key, direction: "desc" }
    refute @view.valid?
    assert_equal [ "A sort goes \"asc\" or \"desc\", not \"sideways\"." ], @view.errors.full_messages
  end

  test "field lists keep only this table's fields; the primary field is never hidden; widths stay in range" do
    @view.update!(hidden_fields: [ @jobs.name.key, @jobs.price.key, "f999", @jobs.price.key ],
      field_order: [ @jobs.status.key, "nope" ], field_widths: { @jobs.price.key => 5_000, @jobs.status.key => "12", "f999" => 100 })
    assert_equal [ @jobs.price.key ], @view.hidden_fields
    assert_equal [ @jobs.status.key ], @view.field_order
    assert_equal({ @jobs.price.key => 800, @jobs.status.key => 60 }, @view.field_widths)
  end

  test "deleting a field leaves every view of the table valid, keeping the rest of each" do
    second = @jobs.table.views.create!(name: "Open first")
    [ @view, second ].each do |view|
      view.update!(filters: [ { field: @jobs.price.key, op: ">", value: "1" }, { field: @jobs.status.key, op: "is", value: @jobs.open } ],
        sorts: [ { field: @jobs.price.key, direction: "desc" }, { field: @jobs.name.key, direction: "asc" } ],
        group_by: { field: @jobs.price.key, direction: "asc" }, hidden_fields: [ @jobs.price.key ],
        field_order: [ @jobs.price.key, @jobs.status.key ], field_widths: { @jobs.price.key => 200, @jobs.status.key => 120 })
    end

    assert Fields::Shape.new(members(:owner), @jobs.table).delete(@jobs.price).ok?

    [ @view, second ].each do |view|
      view.reload
      assert view.valid?, view.errors.full_messages.to_sentence
      assert_equal [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ], view.filters
      assert_equal [ { "field" => @jobs.name.key, "direction" => "asc" } ], view.sorts
      assert_nil view.group_by
      assert_equal [], view.hidden_fields
      assert_equal [ @jobs.status.key ], view.field_order
      assert_equal({ @jobs.status.key => 120 }, view.field_widths)
    end
    assert_equal [ "Roof" ], Rows::Query.new(@jobs.table, member: members(:viewer), filters: @view.filters, sorts: @view.sorts).result.rows.map(&:title)
  end

  test "retyping a field drops what its new type cannot answer; removing a choice drops a filter that names it" do
    @view.update!(filters: [ { field: @jobs.price.key, op: ">", value: "100" }, { field: @jobs.status.key, op: "is", value: @jobs.done } ],
      sorts: [ { field: @jobs.price.key, direction: "asc" } ])

    assert Fields::Shape.new(members(:owner), @jobs.table).retype(@jobs.price, type: "text").ok?
    assert_equal [ @jobs.status.key ], @view.reload.filters.map { it["field"] }
    assert_equal [ @jobs.price.key ], @view.sorts.map { it["field"] }, "text still sorts"

    assert Fields::Shape.new(members(:owner), @jobs.table).update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "Open" } ]).ok?
    assert_equal [], @view.reload.filters
    assert @view.valid?
  end

  test "members changing different fields of one view keep both changes: widths merge, hide, show and move change one field" do
    notes = add_field(@jobs.table, "Notes", "long_text")
    Views::Edit.new(members(:owner), @jobs.table).update(@view, "field_widths" => { @jobs.price.key => 200 })
    stale = View.find(@view.id)
    Views::Edit.new(members(:editor), @jobs.table).update(stale, "field_widths" => { @jobs.status.key => 150 }, "hide" => [ notes.key ])
    Views::Edit.new(members(:owner), @jobs.table).update(View.find(@view.id), "move_field" => { "field" => @jobs.status.key, "before" => @jobs.price.key })
    @view.reload
    assert_equal({ @jobs.price.key => 200, @jobs.status.key => 150 }, @view.field_widths)
    assert_equal [ notes.key ], @view.hidden_fields
    assert_equal [ @jobs.status.key, @jobs.price.key, notes.key ], @view.field_order

    Views::Edit.new(members(:owner), @jobs.table).update(@view, "show" => [ notes.key ], "field_widths" => { @jobs.price.key => nil })
    assert_equal [ [], { @jobs.status.key => 150 } ], [ @view.reload.hidden_fields, @view.field_widths ]
  end

  test "two members adding a sort or a filter at once both keep theirs; each removes only its own" do
    stale = View.find(@view.id)
    edit = ->(member, view, settings) { assert Views::Edit.new(member, @jobs.table).update(view, settings).ok? }
    edit.(members(:owner), @view, "add_sorts" => [ { "field" => @jobs.price.key, "direction" => "desc" } ],
      "add_filters" => [ { "field" => @jobs.price.key, "op" => ">", "value" => "100" } ])
    edit.(members(:editor), stale, "add_sorts" => [ { "field" => @jobs.name.key, "direction" => "asc" } ],
      "add_filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ])
    @view.reload
    assert_equal [ @jobs.price.key, @jobs.name.key ], @view.sorts.map { it["field"] }
    assert_equal [ @jobs.price.key, @jobs.status.key ], @view.filters.map { it["field"] }

    # A sort goes ahead of the one it names, and a field sorts once.
    edit.(members(:owner), View.find(@view.id), "add_sorts" => [ { "field" => @jobs.name.key, "direction" => "desc", "before" => @jobs.price.key } ])
    assert_equal [ [ @jobs.name.key, "desc" ], [ @jobs.price.key, "desc" ] ], @view.reload.sorts.map { it.values_at("field", "direction") }
    edit.(members(:owner), View.find(@view.id), "add_sorts" => [ { "field" => @jobs.price.key, "direction" => "asc", "first" => true } ])
    assert_equal [ [ @jobs.price.key, "asc" ], [ @jobs.name.key, "desc" ] ], @view.reload.sorts.map { it.values_at("field", "direction") }
    edit.(members(:owner), View.find(@view.id), "add_sorts" => [ { "field" => @jobs.name.key, "direction" => "desc", "first" => true } ])

    edit.(members(:editor), stale, "remove_sorts" => [ @jobs.price.key ],
      "remove_filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ])
    @view.reload
    assert_equal [ @jobs.name.key ], @view.sorts.map { it["field"] }
    assert_equal [ { "field" => @jobs.price.key, "op" => ">", "value" => "100" } ], @view.filters

    result = Views::Edit.new(members(:owner), @jobs.table).update(@view, "add_filters" => [ { "field" => @jobs.price.key, "op" => "contains", "value" => "1" } ])
    refute result.ok?
    assert_equal 1, @view.reload.filters.size
  end
end

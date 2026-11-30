require "test_helper"

# A board: columns by a single select field's choices plus "No value", with
# counts through Rows::Query; its settings stay valid as the fields change.
class ViewsBoardTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @edit = Views::Edit.new(members(:editor), @jobs.table)
    @write = Rows::Write.new(members(:editor))
    @gate = @write.create(@jobs.table, @jobs.name.key => "Gate").row
  end

  test "a new board groups by the first single select; its columns follow the choices with counts, No value last" do
    board = @edit.create("layout" => "board").view
    assert_equal [ "board", "Board 2", { "field" => @jobs.status.key, "direction" => "asc" } ], [ board.layout, board.name, board.group_by ]
    assert_equal [ @jobs.price.key ], board.card_fields

    columns = Views::Board.new(board, members(:viewer)).columns
    assert_equal [ [ "Open", 1 ], [ "Done", 1 ], [ "No value", 1 ] ], columns.map { [ it.name, it.count ] }
    assert_equal [ @jobs.open, @jobs.done, View::NO_VALUE ], columns.map(&:id)

    assert_equal %w[Gate], Views::Board.new(board, members(:viewer)).cards(View::NO_VALUE).rows.map(&:title)
    assert_equal %w[Roof], Views::Board.new(board, members(:viewer)).cards(@jobs.open).rows.map(&:title)
  end

  test "renaming a choice renames its column; deleting the field leaves the board valid, asking for another" do
    board = @edit.create("layout" => "board", "hide_columns" => [ @jobs.done ]).view
    assert_equal [ @jobs.done ], board.hidden_columns
    shape = Fields::Shape.new(members(:editor), @jobs.table)
    shape.update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "To do" }, { "id" => @jobs.done, "name" => "Done" } ])
    assert_equal [ "To do", "Done", "No value" ], Views::Board.new(board.reload, members(:editor)).columns.map(&:name)

    assert shape.delete(@jobs.status.reload).ok?
    board.reload
    assert board.valid?
    assert_nil board.group_by
    assert_equal [], board.hidden_columns
    assert_equal [], Views::Board.new(board, members(:editor)).columns
  end

  test "a board groups only by a single select, and retyping its field away drops the grouping" do
    board = @edit.create("layout" => "board").view
    result = @edit.update(board, "group_by" => { "field" => @jobs.price.key, "direction" => "asc" })
    refute result.ok?
    assert_equal [ "A board groups rows by a single select field, and Price is not one." ], result.problems

    Fields::Shape.new(members(:editor), @jobs.table).retype(@jobs.status, type: "text")
    assert_nil board.reload.group_by
  end

  test "columns hide, show, collapse and expand one at a time, and the layout never changes" do
    board = @edit.create("layout" => "board").view
    @edit.update(board, "hide_columns" => [ @jobs.done ], "collapse_columns" => [ View::NO_VALUE, "opt_unknown123" ])
    @edit.update(board, "hide_columns" => [ @jobs.open ])
    assert_equal [ [ @jobs.done, @jobs.open ], [ View::NO_VALUE ] ], [ board.reload.hidden_columns, board.collapsed_columns ]
    @edit.update(board, "show_columns" => [ @jobs.done ], "expand_columns" => [ View::NO_VALUE ], "layout" => "grid")
    assert_equal [ [ @jobs.open ], [], "board" ], [ board.reload.hidden_columns, board.collapsed_columns, board.layout ]

    copy = @edit.duplicate(board).view
    assert_equal [ "board", [ @jobs.open ] ], [ copy.layout, copy.hidden_columns ]
  end

  test "a board for a table with no single select adds one first" do
    table = Page.add_table(created_by: members(:owner), title: "Notes")
    edit = Views::Edit.new(members(:editor), table)
    board = edit.create("layout" => "board").view
    assert_nil board.group_by

    board = edit.create("layout" => "board", "new_field" => { "name" => "Stage", "choices" => "New, Old" }).view
    field = table.fields.reload.find_by!(name: "Stage")
    assert_equal [ "single_select", %w[New Old], field.key ], [ field.type, field.value_type.choices.map { it["name"] }, board.group_by["field"] ]

    refused = edit.create("layout" => "board", "new_field" => { "name" => "Stage" })
    assert_equal [ "This table already has a field called Stage." ], refused.problems
  end

  test "a viewer reads a board but cannot add one" do
    assert_raises(Access::Denied) { Views::Edit.new(members(:viewer), @jobs.table).create("layout" => "board") }
    refute Views::Edit.new(members(:editor), @jobs.table).create("layout" => "timeline").ok?
  end

  test "10,000 rows: a column sends at most 50 cards and counts all of its rows" do
    rows = 10_000.times.map { |i| { @jobs.name.key => "Row #{i}", @jobs.status.key => [ @jobs.open, @jobs.done, nil ][i % 3] }.compact }
    @write.create_rows(@jobs.table, rows)
    board = Views::Board.new(@edit.create("layout" => "board").view, members(:viewer))

    assert_equal [ 3335, 3334, 3334 ], board.columns.map(&:count)
    assert_equal 50, board.cards(@jobs.open).rows.size
    assert_raises(Rows::Query::Invalid) { board.cards(@jobs.open, limit: 500) }
  end
end

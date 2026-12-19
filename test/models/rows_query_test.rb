require "test_helper"

# Reading rows: every filter and sort comes from the table's own fields and
# the operators their types declare; nothing from the request reaches the SQL.
class RowsQueryTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @due = add_field(@table, "Due", "date")
    @tags = add_field(@table, "Tags", "multi_select", { choices: %w[Roof Fence Gate] })
    @done = add_field(@table, "Paid", "checkbox")
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { @due.key => "2026-12-01", @tags.key => %w[Roof Gate], @done.key => true })
    write.update(@jobs.fence, { @due.key => "2026-11-15", @tags.key => %w[Fence] })
    @gate = write.create(@table, { @jobs.name.key => "gate", @jobs.price.key => "450.5" }).row
  end

  test "filters, one operator at a time" do
    {
      [ @jobs.name, "contains", "OO" ] => %w[Roof],
      [ @jobs.name, "does_not_contain", "O" ] => %w[Fence gate],
      [ @jobs.name, "is", "fence" ] => %w[Fence],
      [ @jobs.name, "is_not", "fence" ] => %w[Roof gate],
      [ @jobs.price, ">", "450.5" ] => %w[Roof],
      [ @jobs.price, ">=", 450.5 ] => %w[Roof Fence gate],
      [ @jobs.price, "<", "1,200" ] => %w[Fence gate],
      [ @jobs.price, "=", "$450.50" ] => %w[Fence gate],
      [ @jobs.price, "!=", "450.5" ] => %w[Roof],
      [ @jobs.status, "is", "Open" ] => %w[Roof],
      [ @jobs.status, "is_not", "Open" ] => %w[Fence gate],
      [ @jobs.status, "is_any_of", %w[Open Done] ] => %w[Roof Fence],
      [ @jobs.status, "is_none_of", %w[Done] ] => %w[Roof gate],
      [ @jobs.status, "is_empty", nil ] => %w[gate],
      [ @jobs.status, "is_not_empty", nil ] => %w[Roof Fence],
      [ @due, "<", "2026-11-30" ] => %w[Fence],
      [ @due, "<=", "2026-12-01" ] => %w[Roof Fence],
      [ @tags, "has_any_of", %w[Gate Fence] ] => %w[Roof Fence],
      [ @tags, "has_all_of", %w[Roof Gate] ] => %w[Roof],
      [ @tags, "has_none_of", %w[Roof] ] => %w[Fence gate],
      [ @done, "is", true ] => %w[Roof],
      [ @done, "is", "false" ] => %w[Fence gate]
    }.each do |(field, op, value), titles|
      assert_equal titles, titles_for(filters: [ { "field" => field.key, "op" => op, "value" => value } ]), "#{field.name} #{op} #{value.inspect}"
    end
  end

  test "filters together, with the total before the limit" do
    result = query(filters: [ { field: @jobs.price.key, op: "<", value: 1000 }, { field: @jobs.name.key, op: "contains", value: "e" } ], limit: 1)
    assert_equal %w[Fence], result.rows.map(&:title)
    assert_equal 2, result.total
  end

  test "sorts are stable: blanks last either way, ties by the table's order" do
    assert_equal %w[Fence gate Roof], titles_for(sorts: [ { field: @jobs.price.key } ])
    assert_equal %w[Roof Fence gate], titles_for(sorts: [ { field: @jobs.price.key, direction: "desc" } ])
    assert_equal %w[Fence Roof gate], titles_for(sorts: [ { field: @due.key } ])
    assert_equal %w[Roof Fence gate], titles_for(sorts: [ { field: @due.key, direction: "DESC" } ])
    assert_equal %w[Fence gate Roof], titles_for(sorts: [ { field: @jobs.name.key } ]), "ignoring capitals"
    assert_equal %w[Roof Fence gate], titles_for(sorts: [ { field: @jobs.status.key } ]), "in the order of the choices"
    assert_equal %w[Fence gate Roof], titles_for(sorts: [ { field: @jobs.price.key }, { field: @jobs.name.key } ])
  end

  test "a field that is not on the table, or an operator its type does not declare, is refused" do
    other = create_jobs_table.price
    hostile = [
      { "field" => "f1') OR 1=1 --", "op" => "is", "value" => "x" },
      { "field" => "#{@jobs.price.key}\"); DROP TABLE pages; --", "op" => "=", "value" => 1 },
      { "field" => other.key, "op" => "=", "value" => 1 },
      { "field" => @jobs.price.key, "op" => "= 1 OR 1=1 --", "value" => 1 },
      { "field" => @jobs.price.key, "op" => "contains", "value" => "1" },
      { "field" => @jobs.name.key, "op" => "LIKE", "value" => "%" }
    ]
    error = assert_raises(Rows::Query::Invalid) { query(filters: hostile) }
    assert_equal 6, error.problems.size
    assert_match "This table has no field \"f1') OR 1=1 --\".", error.problems.first
    assert_match "Price cannot be filtered with \"= 1 OR 1=1 --\".", error.problems[3]

    error = assert_raises(Rows::Query::Invalid) { query(sorts: [ { field: @jobs.price.key, direction: "asc; DROP TABLE pages" }, { field: @tags.key } ]) }
    assert_equal [ "A sort goes \"asc\" or \"desc\", not \"asc; drop table pages\".", "Tags cannot be sorted." ], error.problems
    assert Page.exists?(@jobs.roof.id)
  end

  test "values are bound, never part of the SQL" do
    sql = []
    counter = ->(*, payload) { sql << payload[:sql] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      assert_empty titles_for(filters: [ { field: @jobs.name.key, op: "is", value: "' OR '1'='1" } ])
      assert_empty titles_for(filters: [ { field: @jobs.name.key, op: "contains", value: "') OR 1=1 --" } ])
    end
    assert sql.none? { it.include?("OR '1'='1") && !it.include?("''") }, "the quote in the value is escaped"
    assert_equal 3, @table.live_rows.count
  end

  test "values a type cannot compare with are refused with a sentence" do
    error = assert_raises(Rows::Query::Invalid) do
      query(filters: [ { field: @jobs.price.key, op: ">", value: "lots" }, { field: @jobs.status.key, op: "is", value: "Maybe" },
                       { field: @due.key, op: "<", value: "soon" } ])
    end
    assert_equal [ "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.", "Status has no choice called Maybe.", "Due must be a date, like 2026-11-29." ], error.problems
  end

  test "offset and limit are bounded" do
    assert_raises(Rows::Query::Invalid) { query(limit: 501) }
    assert_raises(Rows::Query::Invalid) { query(limit: 0) }
    assert_raises(Rows::Query::Invalid) { query(offset: -1) }
    assert_raises(Rows::Query::Invalid) { query(filters: "price > 1") }
    assert_equal %w[gate], query(offset: 2, limit: 500).rows.map(&:title)
  end

  test "trashed rows are not read, and a member who may not see the table is refused" do
    Rows::Write.new(members(:owner)).trash(@gate)
    assert_equal %w[Roof Fence], titles_for
    assert_raises(Access::Denied) { Rows::Query.new(@table, member: members(:former)).result }
    @table.trash
    assert_raises(Access::Denied) { Rows::Query.new(@table.reload, member: members(:owner)).result }
  end

  test "grouping orders rows by the group field first, blanks last, with each group's value and count" do
    result = Rows::Query.new(@table, member: members(:viewer), group_by: { field: @jobs.status.key }, sorts: [ { field: @jobs.name.key, direction: "desc" } ]).result
    assert_equal %w[Roof Fence gate], result.rows.map(&:title)
    assert_equal [ { value: @jobs.open, count: 1, start: 0 }, { value: @jobs.done, count: 1, start: 1 }, { value: nil, count: 1, start: 2 } ], result.groups

    result = Rows::Query.new(@table, member: members(:viewer), group_by: { "field" => @jobs.price.key, "direction" => "desc" },
      sorts: [ { field: @jobs.name.key, direction: "desc" } ], offset: 1, limit: 2).result
    assert_equal %w[gate Fence], result.rows.map(&:title), "a block far in keeps the groups' order"
    assert_equal [ [ 1200, 1, 0 ], [ 450.5, 2, 1 ] ], result.groups.map { it.values_at(:value, :count, :start) }

    result = Rows::Query.new(@table, member: members(:viewer), group_by: { field: @done.key }).result
    assert_equal [ [ true, 1 ], [ false, 2 ] ], result.groups.map { it.values_at(:value, :count) }
    assert_nil Rows::Query.new(@table, member: members(:viewer)).result.groups
  end

  test "past the most groups, the rest are counted as one more" do
    stub_const(Rows::Query, :MAXIMUM_GROUPS, 2) do
      groups = Rows::Query.new(@table, member: members(:viewer), group_by: { field: @jobs.name.key }).result.groups
      assert_equal [ 1, 1, 1 ], groups.map { it[:count] }
      assert_equal [ nil, nil, true ], groups.map { it[:more] }
    end
  end

  test "a grouping the table cannot answer is refused with a sentence" do
    error = assert_raises(Rows::Query::Invalid) { Rows::Query.new(@table, member: members(:viewer), group_by: { field: @tags.key }).result }
    assert_equal [ "Rows cannot be grouped by Tags." ], error.problems
    error = assert_raises(Rows::Query::Invalid) { Rows::Query.new(@table, member: members(:viewer), group_by: "Status").result }
    assert_equal [ "A grouping is an object with a field and a direction." ], error.problems
  end

  test "q finds rows matching text, numbers, select choice names and people, composing with filters" do
    assignee = add_field(@table, "Assignee", "person")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { assignee.key => members(:editor).id })

    assert_equal %w[Roof], titles_for(q: "roo")
    assert_equal %w[Fence gate], titles_for(q: "450")
    assert_equal %w[Fence], titles_for(q: "don")
    assert_equal %w[Roof], titles_for(q: members(:editor).name)
    assert_equal [], titles_for(q: "oof", filters: [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.done } ])
  end

  private
    def query(**options)
      Rows::Query.new(@table, member: members(:viewer), **options).result
    end

    def titles_for(**options) = query(**options).rows.map(&:title)

    def stub_const(owner, name, value)
      before = owner.const_get(name)
      owner.send(:remove_const, name)
      owner.const_set(name, value)
      yield
    ensure
      owner.send(:remove_const, name)
      owner.const_set(name, before)
    end
end

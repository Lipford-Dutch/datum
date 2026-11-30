require "test_helper"

# Changing views: Access decides, a table keeps one view, and each view's
# settings are its own.
class ViewsEditTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @edit = Views::Edit.new(members(:editor), @jobs.table)
    @first = @jobs.table.views.sole
  end

  test "an editor adds, changes, duplicates, reorders and deletes views; each keeps its own settings" do
    second = @edit.create("name" => "By price", "sorts" => [ { "field" => @jobs.price.key, "direction" => "desc" } ]).view
    assert @edit.update(@first, "hidden_fields" => [ @jobs.price.key ], "frozen_fields" => 2).ok?

    assert_equal [ "All rows", "By price" ], @jobs.table.views.reload.map(&:name)
    assert_equal [ [ @jobs.price.key ], [] ], [ @first.reload.hidden_fields, second.reload.hidden_fields ]
    assert_equal [ [], [ { "field" => @jobs.price.key, "direction" => "desc" } ] ], [ @first.sorts, second.sorts ]

    copy = @edit.duplicate(@first).view
    assert_equal [ "All rows", "Copy of All rows", "By price" ], @jobs.table.views.reload.map(&:name)
    assert_equal [ [ @jobs.price.key ], 2 ], [ copy.hidden_fields, copy.frozen_fields ]

    @edit.move(second, before: @first)
    assert_equal [ "By price", "All rows", "Copy of All rows" ], @jobs.table.views.reload.map(&:name)

    assert @edit.delete(copy).ok?
    assert @edit.delete(@first).ok?
    result = @edit.delete(second)
    refute result.ok?
    assert_equal [ "A table always keeps one view, so its last view cannot be deleted." ], result.problems
    assert_equal [ "By price" ], @jobs.table.views.reload.map(&:name)
  end

  # The second member's copy of the view was read before the first move landed.
  test "a move of a view read before another move landed still writes its own place" do
    second = @edit.create("name" => "Second").view
    third = @edit.create("name" => "Third").view
    stale = View.find(second.id) # read at position 1

    @edit.move(View.find(third.id), before: @first) # Second is now at 2
    @edit.move(stale, before: @first)               # Second lands at 1, the place its copy already says

    assert_equal [ "Third", "Second", "All rows" ], @jobs.table.views.reload.map(&:name)
    assert_equal [ 0, 1, 2 ], @jobs.table.views.map(&:position), "no two views share a position"
  end

  test "a refused setting changes nothing and says why" do
    result = @edit.update(@first, "name" => "", "filters" => [ { "field" => @jobs.status.key, "op" => ">", "value" => "x" } ])
    refute result.ok?
    assert_equal [ "Name is needed.", "Status cannot be filtered with \">\". It takes: is, is_not, is_any_of, is_none_of, is_empty, is_not_empty." ], result.problems
    assert_equal [ "All rows", [] ], [ @first.reload.name, @first.filters ]
  end

  test "a viewer may not change views" do
    edit = Views::Edit.new(members(:viewer), @jobs.table)
    assert_raises(Access::Denied) { edit.update(@first, "name" => "Mine") }
    assert_raises(Access::Denied) { edit.create }
    assert_raises(Access::Denied) { edit.delete(@first) }
    assert_equal "All rows", @first.reload.name
  end
end

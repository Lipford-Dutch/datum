require "test_helper"

# The tree has a real maximum depth, so every walk up or down it is whole.
class PageDepthTest < ActiveSupport::TestCase
  test "a page cannot be added deeper than MAX_DEPTH" do
    deepest = chain(Page::Tree::MAX_DEPTH)

    error = assert_raises(Page::Tree::InvalidMove) { Page.add(parent: deepest, created_by: members(:owner)) }
    assert_equal "Pages can be nested at most 30 levels deep", error.message
  end

  test "a move counts the depth of everything under the page it moves" do
    deep = chain(Page::Tree::MAX_DEPTH - 1)               # at depth 29
    two_levels = Page.add(created_by: members(:owner), title: "Two levels")
    child = Page.add(parent: two_levels, created_by: members(:owner))
    child.trash # trashed pages under it still count: a restore brings them back

    assert_raises(Page::Tree::InvalidMove) { two_levels.move_to(parent: deep) }   # its child would be at 31
    assert_nil two_levels.reload.parent_id

    two_levels.move_to(parent: deep.parent)                # at 29, its child at 30
    assert_equal deep.parent, two_levels.reload.parent
  end

  test "a walk cut short by a tree deeper than the walk guard refuses access" do
    deepest = chain(Page::Tree::WALK_LIMIT + 5, through: :create)
    pages_above = deepest.self_and_ancestors
    assert_operator pages_above.size, :<=, Page::Tree::WALK_LIMIT + 1

    assert_not Access.new(members(:owner)).allow?(:view, deepest)
  end

  private
    # A chain of pages, depth levels deep from the top level; returns the deepest.
    # through: :create builds it straight in the table, past the depth check.
    def chain(depth, through: :add)
      (1..depth).reduce(nil) do |parent, level|
        if through == :add
          Page.add(parent: parent, created_by: members(:owner), title: "Level #{level}")
        else
          Page.create!(parent: parent, created_by: members(:owner), title: "Level #{level}")
        end
      end
    end
end

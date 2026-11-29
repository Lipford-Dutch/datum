require "test_helper"

class PageTest < ActiveSupport::TestCase
  test "a page is added last among its siblings" do
    page = Page.add(parent: pages(:projects), created_by: members(:editor), title: "Budget")

    assert_equal [ pages(:plans), page ], pages(:projects).children.to_a
    assert_equal "page", page.kind
  end

  test "a blank title reads Untitled, and a title has a limit" do
    page = Page.add(created_by: members(:editor))
    assert_equal "Untitled", page.name

    assert_not page.update(title: "x" * (Page::TITLE_MAXIMUM + 1))
  end

  test "a page cannot move under itself or one of its descendants" do
    projects = pages(:projects)

    assert_raises(Page::Tree::InvalidMove) { projects.move_to(parent: projects) }
    assert_raises(Page::Tree::InvalidMove) { projects.move_to(parent: pages(:plans)) }
    assert_raises(Page::Tree::InvalidMove) { projects.move_to(parent: pages(:drawings)) }

    assert_nil projects.reload.parent_id
    assert_equal pages(:projects), pages(:plans).reload.parent
  end

  test "a page cannot move into the trash or under a page in it" do
    assert_raises(Page::Tree::InvalidMove) { pages(:handbook).move_to(parent: pages(:old_notes)) }

    pages(:projects).trash
    assert_raises(Page::Tree::InvalidMove) { pages(:handbook).move_to(parent: pages(:plans)) }
    assert_nil pages(:handbook).reload.parent_id
  end

  test "moving nests a page, and before places it among its new siblings" do
    pages(:handbook).move_to(parent: pages(:projects), before: pages(:plans))
    assert_equal [ pages(:handbook), pages(:plans) ], pages(:projects).children.to_a

    pages(:drawings).move_to(parent: nil, before: pages(:projects))
    assert_equal [ pages(:drawings), pages(:projects), pages(:old_notes) ], Page.roots.ordered.to_a
  end

  test "a sibling given as before that is not a child of the parent means last" do
    pages(:drawings).move_to(parent: nil, before: pages(:plans))

    assert_equal pages(:drawings), Page.roots.untrashed.ordered.last
  end

  test "equal positions keep one stable order, and a move renumbers them" do
    a, b, c = 3.times.map { |i| Page.create!(title: "Page #{i}", created_by: members(:owner), parent: pages(:handbook), position: 0) }
    assert_equal [ a, b, c ], pages(:handbook).children.to_a, "ties fall back to the order they were added"

    c.move_to(parent: pages(:handbook), before: b)
    assert_equal [ a, c, b ], pages(:handbook).children.reload.to_a
    assert_equal [ 0, 1, 2 ], pages(:handbook).children.map(&:position)
  end

  test "the breadcrumb is the ancestors from the top" do
    assert_equal [ pages(:projects), pages(:plans) ], pages(:drawings).ancestors
    assert_empty pages(:projects).ancestors
  end

  test "a kind other than the known ones is refused" do
    page = Page.new(title: "T", created_by: members(:owner), kind: "spreadsheet")
    assert_not page.valid?
  end
end

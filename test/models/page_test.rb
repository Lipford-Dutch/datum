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
    assert_equal [ pages(:drawings), pages(:projects), pages(:old_notes) ], Page.where(parent_id: nil).ordered.to_a
  end

  test "a sibling given as before that is not a child of the parent means last" do
    pages(:drawings).move_to(parent: nil, before: pages(:plans))

    assert_equal pages(:drawings), Page.where(parent_id: nil).untrashed.ordered.last
  end

  test "equal positions keep one stable order, and a move renumbers them" do
    a, b, c = 3.times.map { |i| Page.create!(title: "Page #{i}", created_by: members(:owner), parent: pages(:handbook), position: 0) }
    assert_equal [ a, b, c ], pages(:handbook).children.to_a, "ties fall back to the order they were added"

    c.move_to(parent: pages(:handbook), before: b)
    assert_equal [ a, c, b ], pages(:handbook).children.reload.to_a
    assert_equal [ 0, 1, 2 ], pages(:handbook).children.map(&:position)
  end

  # Two requests at once, stepped in a fixed order: the second read its page
  # before the first committed, so its copy holds a position the first changed.
  test "a move by a page read before another move landed still writes its own place" do
    handbook = pages(:handbook)
    c0, c1, c2, c3, c4, c5 = 6.times.map { Page.add(parent: handbook, created_by: members(:owner), title: "Child #{it}") }
    stale = Page.find(c3.id) # read at position 3

    Page.find(c5.id).move_to(parent: handbook, before: c0) # c3 is now at 4
    stale.move_to(parent: handbook, before: c2)            # lands at 3, the place its copy already says

    assert_equal [ c5, c0, c1, c3, c2, c4 ], handbook.children.reload.to_a
    assert_equal [ 0, 1, 2, 3, 4, 5 ], handbook.children.map(&:position), "no two siblings share a position"
  end

  test "a move by a page read before another move took it elsewhere still lands where it was sent" do
    stale = Page.find(pages(:drawings).id) # read under Plans
    Page.find(pages(:drawings).id).move_to(parent: pages(:handbook))

    stale.move_to(parent: pages(:plans))

    assert_equal pages(:plans), pages(:drawings).reload.parent
    assert_empty pages(:handbook).children.reload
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

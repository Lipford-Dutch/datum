require "test_helper"

# The one access check, as a table of member, page and expected answer.
class AccessTest < ActiveSupport::TestCase
  setup do
    # Drawings is under Plans, and Plans goes to the trash.
    pages(:plans).trash
  end

  # [ member, page (nil: the top level), view?, edit? ]
  ANSWERS = [
    [ :owner,  :projects,  true,  true ],
    [ :editor, :projects,  true,  true ],
    [ :viewer, :projects,  true,  false ],
    [ :former, :projects,  false, false ],
    [ nil,     :projects,  false, false ],
    [ :owner,  nil,        true,  true ],
    [ :editor, nil,        true,  true ],
    [ :viewer, nil,        true,  false ],
    [ :former, nil,        false, false ],
    [ nil,     nil,        false, false ],
    # In the trash, and under a page in the trash: visible to nobody outside the trash.
    [ :owner,  :plans,     false, false ],
    [ :owner,  :drawings,  false, false ],
    [ :viewer, :old_notes, false, false ]
  ].freeze

  # [ member, page, may restore or delete for good? ]
  IN_THE_TRASH = [
    [ :owner,  :plans,     true ],
    [ :editor, :old_notes, true ],
    [ :viewer, :old_notes, false ],
    [ :former, :old_notes, false ],
    [ nil,     :old_notes, false ],
    [ :owner,  :drawings,  false ], # under a trashed page, not trashed itself
    [ :owner,  :handbook,  false ]  # not in the trash at all
  ].freeze

  test "view and edit" do
    ANSWERS.each do |member, page, view, edit|
      access = Access.new(member && members(member))
      page = page && pages(page)
      assert_equal view, access.allow?(:view, page), "#{member.inspect} view #{page&.title.inspect}"
      assert_equal edit, access.allow?(:edit, page), "#{member.inspect} edit #{page&.title.inspect}"
    end
  end

  test "pages in the trash" do
    IN_THE_TRASH.each do |member, page, allowed|
      access = Access.new(member && members(member))
      assert_equal allowed, access.allow?(:edit, pages(page), trashed: true), "#{member.inspect} #{page}"
    end
  end

  test "the visible pages are every page outside the trash, for any active member" do
    expected = [ pages(:projects), pages(:handbook) ].sort_by(&:id)
    %i[owner editor viewer].each do |member|
      assert_equal expected, Access.new(members(member)).visible.order(:id).to_a, member
    end
    assert_empty Access.new(members(:former)).visible
    assert_empty Access.new(nil).visible
  end

  test "children of a page, in order, outside the trash" do
    access = Access.new(members(:viewer))
    assert_equal [ pages(:projects), pages(:handbook) ], access.children_of(nil).to_a
    assert_empty access.children_of(pages(:projects)), "Plans is in the trash"
    assert_empty access.children_of(pages(:plans)), "Plans itself cannot be seen"
  end

  test "the trash lists trashed pages for editors and owners only" do
    expected = [ pages(:plans), pages(:old_notes) ].sort_by(&:id)
    assert_equal expected, Access.new(members(:editor)).trashed.order(:id).to_a
    assert_empty Access.new(members(:viewer)).trashed
  end

  test "an unknown level is a mistake, not a no" do
    assert_raises(ArgumentError) { Access.new(members(:owner)).allow?(:delete, pages(:handbook)) }
  end
end

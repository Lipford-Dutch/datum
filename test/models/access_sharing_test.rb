require "test_helper"

# The one access check with sharing, as a table of member, page and expected
# answer. The tree (fixtures, plus three pages added here):
#
#   Projects      restricted: Eddie (edit), Vera (edit, but she is a viewer), Fran (edit, deactivated)
#     Plans       open: follows Projects
#       Specs     open: follows Projects, two levels down
#         Details open: follows Projects, three levels down
#       Drawings  restricted further: Vera (view), Ed Two (edit), not Eddie
#         Sketches open: follows Drawings
#   Handbook      restricted: Eddie (view)
#   Notes         open
class AccessSharingTest < ActiveSupport::TestCase
  setup do
    @two = Member.create!(name: "Ed Two", email: "ed2@example.com", password: "correct horse battery", role: "editor")
    owner = members(:owner)
    @pages = {
      projects: pages(:projects), plans: pages(:plans), drawings: pages(:drawings), handbook: pages(:handbook),
      specs: Page.add(parent: pages(:plans), created_by: owner, title: "Specs")
    }
    @pages[:details] = Page.add(parent: @pages[:specs], created_by: owner, title: "Details")
    @pages[:sketches] = Page.add(parent: pages(:drawings), created_by: owner, title: "Sketches")
    @pages[:notes] = Page.add(created_by: owner, title: "Notes")

    restrict :projects, editor: "edit", viewer: "edit", former: "edit"
    restrict :drawings, viewer: "view", two: "edit"
    restrict :handbook, editor: "view"
  end

  # [ member, page, view?, edit? ]
  ANSWERS = [
    # Owners always get in.
    [ :owner, :projects, true, true ], [ :owner, :drawings, true, true ], [ :owner, :sketches, true, true ],
    [ :owner, :handbook, true, true ], [ :owner, :notes, true, true ],
    # On the list with edit: in, and everything that follows the page, three levels down.
    [ :editor, :projects, true, true ], [ :editor, :plans, true, true ], [ :editor, :specs, true, true ],
    [ :editor, :details, true, true ],
    # A child restricted further, without Eddie on its list: out, and so is what follows it.
    [ :editor, :drawings, false, false ], [ :editor, :sketches, false, false ],
    # A view share: views, never edits, even as an editor.
    [ :editor, :handbook, true, false ],
    [ :editor, :notes, true, true ],
    # A viewer with an edit share still only views.
    [ :viewer, :projects, true, false ], [ :viewer, :details, true, false ],
    [ :viewer, :drawings, true, false ], [ :viewer, :sketches, true, false ],
    [ :viewer, :handbook, false, false ], [ :viewer, :notes, true, false ],
    # On the child's list but not the parent's: the nearest restricted page decides.
    [ :two, :projects, false, false ], [ :two, :plans, false, false ], [ :two, :details, false, false ],
    [ :two, :drawings, true, true ], [ :two, :sketches, true, true ],
    [ :two, :handbook, false, false ], [ :two, :notes, true, true ],
    # A deactivated member and nobody: nothing, share or not.
    [ :former, :projects, false, false ], [ :former, :notes, false, false ],
    [ nil, :projects, false, false ], [ nil, :notes, false, false ]
  ].freeze

  test "who gets in, at which level" do
    ANSWERS.each do |member, page, view, edit|
      access = Access.new(member_for(member))
      assert_equal view, access.allow?(:view, @pages[page]), "#{member.inspect} view #{page}"
      assert_equal edit, access.allow?(:edit, @pages[page]), "#{member.inspect} edit #{page}"
    end
  end

  test "the lists agree with the one-page answers" do
    %i[owner editor viewer two former].each do |member|
      access = Access.new(member_for(member))
      expected = @pages.values.select { access.allow?(:view, it) }.map(&:id).sort
      listed = access.visible.where(id: @pages.values.map(&:id)).pluck(:id).sort
      assert_equal expected, listed, "visible for #{member}"

      @pages.each_value do |parent|
        next unless access.allow?(:view, parent)

        expected = Page.where(parent_id: parent.id).select { access.allow?(:view, it) }.map(&:id).sort
        assert_equal expected, access.children_of(parent).pluck(:id).sort, "children of #{parent.title} for #{member}"
      end
    end
  end

  test "the trash lists a trashed page only to members who could edit it" do
    [ :sketches, :details, :handbook ].each { @pages[it].trash }

    { owner: %w[Details Handbook Sketches], editor: %w[Details], two: %w[Sketches], viewer: [] }.each do |member, titles|
      listed = Access.new(member_for(member)).trashed.where.not(id: pages(:old_notes).id).pluck(:title).sort
      assert_equal titles, listed, member
    end
  end

  test "a trashed row follows its table into the trash list" do
    jobs = create_jobs_table(parent: @pages[:drawings])
    Rows::Write.new(members(:owner)).trash(jobs.roof)

    assert_includes Access.new(@two).trashed, jobs.roof
    assert_not_includes Access.new(members(:editor)).trashed, jobs.roof
  end

  test "a restricted table hides its rows, its fields and its row JSON" do
    jobs = create_jobs_table(parent: @pages[:drawings])

    assert_empty Access.new(members(:editor)).rows_of(jobs.table)
    assert_not Access.new(members(:editor)).allow?(:view, jobs.roof)
    assert_raises(Access::Denied) { Rows::Query.new(jobs.table, member: members(:editor)).result }
    assert_raises(Access::Denied) { Fields::Shape.new(members(:editor), jobs.table).add(name: "Mine", type: "text") }
    assert_equal 2, Access.new(@two).rows_of(jobs.table).count
  end

  # [ linked page, page, view through the link? ]
  LINKS = [
    [ :projects, :projects, true ], [ :projects, :plans, true ], [ :projects, :details, true ],
    [ :projects, :drawings, false ], [ :projects, :sketches, false ], # restricted below the link
    [ :projects, :handbook, false ], [ :projects, :notes, false ],
    [ :drawings, :drawings, true ], [ :drawings, :sketches, true ], [ :drawings, :plans, false ],
    [ :notes, :notes, true ], [ :notes, :projects, false ]
  ].freeze

  test "a public link views its page and what is under it, up to a restricted page, and never edits" do
    links = LINKS.map(&:first).uniq.to_h { [ it, Sharing.new(members(:owner), @pages[it]).create_link ] }

    LINKS.each do |linked, page, view|
      access = Access.new(nil, link: Share.find_link(links[linked].token))
      assert_equal view, access.allow?(:view, @pages[page]), "link on #{linked}, view #{page}"
      assert_not access.allow?(:edit, @pages[page]), "link on #{linked}, edit #{page}"
    end
    assert_empty Access.new(nil, link: Share.find_link(links[:projects].token)).visible
  end

  test "a switched-off or unknown link opens nothing" do
    sharing = Sharing.new(members(:owner), @pages[:notes])
    token = sharing.create_link.token
    sharing.switch_off_link

    assert_nil Share.find_link(token)
    assert_nil Share.find_link("unknown")
    assert_nil Share.find_link(nil)
    assert_not Access.new(nil, link: Share.find_link(token)).allow?(:view, @pages[:notes])
  end

  test "a page under a page in the trash stays hidden, restricted or not" do
    @pages[:projects].trash
    assert_not Access.new(members(:owner)).allow?(:view, @pages[:drawings].reload)
    assert_not Access.new(@two).allow?(:view, @pages[:sketches].reload)
  end

  test "who may view a page, for live updates" do
    assert_equal %w[editor owner viewer], names(Access.members_who_may_view(@pages[:details]))
    assert_equal %w[owner two viewer], names(Access.members_who_may_view(@pages[:sketches]))
    assert_equal Member.active.count, Access.members_who_may_view(@pages[:notes]).count
  end

  private
    def member_for(key)
      case key
      when nil then nil
      when :two then @two
      else members(key)
      end
    end

    # Restricts a page through Sharing as the owner, with only these members
    # on its list (it starts as a copy of the list it inherited).
    def restrict(page, **levels)
      sharing = Sharing.new(members(:owner), @pages[page])
      sharing.restrict
      @pages[page].shares.for_members.each { sharing.remove(it.member) }
      levels.each do |member, level|
        someone = member_for(member)
        if someone.active?
          sharing.add(someone, level)
        else
          @pages[page].shares.create!(member: someone, level: level, created_by: members(:owner))
        end
      end
    end

    def names(members)
      members.map { it == @two ? "two" : fixture_name(it) }.sort
    end

    def fixture_name(member)
      %i[owner editor viewer former].find { members(it) == member }.to_s
    end
end

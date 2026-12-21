require "test_helper"

# A view's public link (#103) as Sharing makes it and every notice about
# public links names it: one live link per view beside the table's own, the
# restrict and move sentences naming "the view X of Y", switching off with
# the rest, and a move never bringing a page under a view's link.
class ViewLinkTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table(parent: pages(:plans))
    @view = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Open jobs",
      "filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]).view
  end

  test "a table holds its own link and one live link per view, and making one again replaces only that view's" do
    sharing = Sharing.new(members(:editor), @jobs.table)
    page_link = sharing.create_link
    first = sharing.create_view_link(@view)
    other = sharing.create_view_link(Views::Edit.new(members(:owner), @jobs.table).create("name" => "Every job").view)
    second = sharing.create_view_link(@view)

    assert first.reload.revoked_at, "the view's old link is off"
    assert [ page_link, other, second ].all? { it.reload.revoked_at.nil? }
    assert_equal page_link, sharing.link, "the table's own link is the one without a view"
    assert_equal second, Share.find_link(second.token)
    assert_nil Share.find_link(first.token)
    assert_raises(ActiveRecord::RecordNotUnique) do
      Share.new_link(page: @jobs.table, view: @view, created_by: members(:owner)).save!(validate: false)
    end
  end

  test "a view link belongs to its own table's views, and a viewer may not make one" do
    other = create_jobs_table(title: "Other")
    assert_not Share.new_link(page: @jobs.table, view: other.table.views.first, created_by: members(:owner)).valid?
    assert_raises(Access::Denied) { Sharing.new(members(:viewer), @jobs.table).create_view_link(@view) }
    assert_raises(Sharing::Refused) { Sharing.new(members(:owner), @jobs.table).create_view_link(Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Ask").view) }
  end

  test "restricting the table or a page above it names the view link, and switching the links off includes it" do
    Sharing.new(members(:owner), @jobs.table).create_view_link(@view)
    links = Sharing.links_below(pages(:plans))
    assert_equal [ @view.id ], links.map(&:view_id)
    assert_equal "The public link on the view Open jobs of Jobs will stay on: anyone holding it can still see that view's rows, whoever is on the list.",
      Sharing.links_sentence(members(:editor), links, tense: :will_stay)

    Sharing.new(members(:owner), pages(:plans)).create_link
    both = Sharing.links_sentence(members(:editor), Sharing.links_below(pages(:projects)), tense: :now)
    assert_equal "The public links on Plans and the view Open jobs of Jobs are on: anyone holding them can see what each shares, whoever is on the list.", both

    Sharing.new(members(:owner), @jobs.table).restrict
    assert_equal "The public link on 1 other page stays on: anyone holding it can still see that view's rows, whoever is on the list.",
      Sharing.links_sentence(members(:viewer), Sharing.links_below(@jobs.table)), "a table the member may not see is only counted"

    Sharing.new(members(:owner), pages(:projects)).restrict(switch_off_links: true)
    assert_empty Sharing.links_below(pages(:projects))
  end

  test "a move under a restricted page names the view link; a view link never brings a page under it" do
    Sharing.new(members(:owner), @jobs.table).create_view_link(@view)
    Sharing.new(members(:owner), pages(:handbook)).restrict
    notice = Sharing.move_notice(pages(:plans), pages(:handbook), member: members(:owner))
    assert_includes notice.last, "the view Open jobs of Jobs stays on"
    assert_empty Sharing.move_notice(pages(:drawings), pages(:projects)), "no page comes under a view's link"
  end

  test "a view link's access: the table and the rows its filter keeps, nothing else, never editing" do
    link = Sharing.new(members(:owner), @jobs.table).create_view_link(@view)
    access = Access.new(nil, link: Share.find_link(link.token))
    assert access.allow?(:view, @jobs.table)
    assert access.allow?(:view, @jobs.roof)
    assert_not access.allow?(:view, @jobs.fence), "Done: the filter leaves it out"
    [ pages(:plans), pages(:projects), pages(:drawings) ].each { assert_not access.allow?(:view, it) }
    [ @jobs.table, @jobs.roof, nil ].each { assert_not access.allow?(:edit, it) }
    assert_empty access.rows_of(@jobs.table)
    assert_not access.vouched?(pages(:handbook)), "a vouch is for a table, as its maker sees it"
  end
end

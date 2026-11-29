require "test_helper"
require "turbo/broadcastable/test_helper"

# Changing who may see a page, through Sharing; and what follows a move,
# a restore and a delete for good.
class SharingTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  include ActionCable::TestHelper

  setup do
    @projects = pages(:projects)
    @plans = pages(:plans)
    @handbook = pages(:handbook)
  end

  test "restricting a page you would lock yourself out of adds you with edit" do
    Sharing.new(members(:editor), @handbook).restrict

    assert @handbook.reload.restricted?
    assert_equal [ [ members(:editor).id, "edit" ] ], @handbook.shares.for_members.pluck(:member_id, :level)
    assert Access.new(members(:editor)).allow?(:edit, @handbook)
    assert_not Access.new(members(:viewer)).allow?(:view, @handbook)
  end

  test "an owner restricting a page starts an empty list: owners always get in" do
    Sharing.new(members(:owner), @handbook).restrict
    assert_empty @handbook.shares
    assert Access.new(members(:owner)).allow?(:edit, @handbook)
  end

  test "a child's own list starts as a copy of the list it inherited" do
    sharing = Sharing.new(members(:owner), @projects)
    sharing.restrict
    sharing.add(members(:viewer), "view")
    sharing.add(members(:editor), "edit")

    Sharing.new(members(:editor), @plans).restrict

    assert_equal [ [ members(:editor).id, "edit" ], [ members(:viewer).id, "view" ] ].sort,
      @plans.shares.for_members.pluck(:member_id, :level).sort
  end

  test "opening a page takes its list away, and it follows the page above it again" do
    Sharing.new(members(:owner), @projects).restrict
    sharing = Sharing.new(members(:owner), @plans)
    sharing.restrict
    sharing.add(members(:viewer), "view")
    assert Access.new(members(:viewer)).allow?(:view, @plans.reload)

    sharing.open

    assert_not @plans.reload.restricted?
    assert_empty @plans.shares
    assert_not Access.new(members(:viewer)).allow?(:view, @plans), "follows Projects, which Vera is not on"
  end

  test "members are added only to a page's own list, and only active ones at a known level" do
    refusal = assert_raises(Sharing::Refused) { Sharing.new(members(:owner), @handbook).add(members(:viewer), "view") }
    assert_equal "This page is open to every member. Restrict it first.", refusal.message

    Sharing.new(members(:owner), @projects).restrict
    refusal = assert_raises(Sharing::Refused) { Sharing.new(members(:owner), @plans).add(members(:viewer), "view") }
    assert_equal "This page follows the sharing of Projects. Change it there, or give this page its own list.", refusal.message

    sharing = Sharing.new(members(:owner), @projects)
    assert_raises(Sharing::Refused) { sharing.add(members(:former), "view") }
    assert_raises(Sharing::Refused) { sharing.add(nil, "view") }
    refusal = assert_raises(Sharing::Refused) { sharing.add(members(:viewer), "admin") }
    assert_equal "A member's level is view or edit.", refusal.message
    assert_empty @projects.shares
  end

  test "one share per member per page: adding again changes the level" do
    sharing = Sharing.new(members(:owner), @projects)
    sharing.restrict
    sharing.add(members(:viewer), "view")
    sharing.add(members(:viewer), "edit")

    assert_equal [ "edit" ], @projects.shares.for_members.where(member: members(:viewer)).pluck(:level)
    assert_raises(ActiveRecord::RecordNotUnique) do
      Share.insert_all!([ { page_id: @projects.id, member_id: members(:viewer).id, level: "view", created_by_id: members(:owner).id } ])
    end
  end

  test "you cannot change your own access, unless you are an owner" do
    sharing = Sharing.new(members(:editor), @handbook)
    sharing.restrict

    assert_raises(Sharing::Refused) { sharing.remove(members(:editor)) }
    assert_raises(Sharing::Refused) { sharing.add(members(:editor), "view") }
    assert Access.new(members(:editor)).allow?(:edit, @handbook.reload)

    Sharing.new(members(:owner), @handbook).remove(members(:editor))
    assert_not Access.new(members(:editor)).allow?(:view, @handbook.reload)
  end

  test "only a member who may edit the page may change its sharing, and never on a row" do
    assert_raises(Access::Denied) { Sharing.new(members(:viewer), @handbook).restrict }
    assert_raises(Access::Denied) { Sharing.new(members(:viewer), @handbook).create_link }

    Sharing.new(members(:owner), @handbook).restrict
    assert_raises(Access::Denied) { Sharing.new(members(:editor), @handbook).open }

    jobs = create_jobs_table
    refusal = assert_raises(Sharing::Refused) { Sharing.new(members(:owner), jobs.roof).restrict }
    assert_equal "A row follows the sharing of its table.", refusal.message
    assert_raises(Sharing::Refused) { Sharing.new(members(:owner), jobs.roof).create_link }
  end

  test "a public link: one switched on per page, its token kept only as a digest" do
    sharing = Sharing.new(members(:editor), @handbook)
    first = sharing.create_link
    second = sharing.create_link

    assert_nil Share.find_link(first.token), "making a new link switches the old one off"
    assert_equal second, Share.find_link(second.token)
    assert_equal 1, @handbook.shares.links.switched_on.count
    assert_not Share.where(token_digest: second.token).exists?
    assert_nil Share.find(second.id).token

    sharing.switch_off_link
    assert_nil Share.find_link(second.token)
  end

  test "moving a page under a restricted page is said first, and refused until confirmed" do
    Sharing.new(members(:owner), @projects).restrict

    notice = Sharing.move_notice(@handbook, @projects)
    assert_equal [ "Handbook will follow the sharing of Projects: only the members it is shared with, and owners, will see it." ], notice

    error = assert_raises(Page::Tree::InvalidMove) { @handbook.move_to(parent: @projects) }
    assert_match "Moving Handbook there changes who can see it.", error.message
    assert_nil @handbook.reload.parent_id

    @handbook.move_to(parent: @projects, sharing_confirmed: true)
    assert_equal @projects, @handbook.reload.parent
    assert_not Access.new(members(:editor)).allow?(:view, @handbook)
  end

  test "moving out from under a restriction, or under a public link, is said too; a move that changes nothing is not" do
    Sharing.new(members(:owner), @projects).restrict
    assert_equal [ "Plans will no longer be restricted: every member will see it." ], Sharing.move_notice(@plans, nil)
    assert_empty Sharing.move_notice(@plans, @projects)
    assert_empty Sharing.move_notice(pages(:drawings), @projects)

    Sharing.new(members(:owner), @handbook).create_link
    assert_includes Sharing.move_notice(@plans, @handbook), "Anyone with the public link of Handbook will see it."

    Sharing.new(members(:owner), @plans).restrict
    assert_empty Sharing.move_notice(@plans, nil), "a page with its own list keeps it wherever it goes"
  end

  test "moving a page with public links under a restricted page says the links stay on, naming what the mover may see" do
    Sharing.new(members(:owner), @projects).restrict
    Sharing.new(members(:owner), @handbook).create_link
    child = Page.add(parent: @handbook, created_by: members(:owner), title: "Hidden child")
    Sharing.new(members(:owner), child).restrict
    Sharing.new(members(:owner), child).create_link

    notice = Sharing.move_notice(@handbook, @projects, member: members(:editor))
    assert_includes notice, "The public links on Handbook and 1 other page stay on: anyone holding them can still see " \
      "those pages and what is under them, whoever is on the list."
    assert_includes Sharing.move_notice(@handbook, @projects, member: members(:owner)).last, "on Handbook and Hidden child stay on"
    assert_nil Sharing.move_links_notice(pages(:plans), @projects), "a move within the same restriction changes nothing"
  end

  test "a move can switch off, in the same step, the links the mover may edit; the others stay on" do
    Sharing.new(members(:owner), @projects).restrict
    Sharing.new(members(:owner), @projects).add(members(:editor), "edit")
    mine = Sharing.new(members(:owner), @handbook).create_link
    child = Page.add(parent: @handbook, created_by: members(:owner), title: "Hidden child")
    Sharing.new(members(:owner), child).restrict
    theirs = Sharing.new(members(:owner), child).create_link

    @handbook.move_to(parent: @projects, sharing_confirmed: true, switch_off_links: true, by: members(:editor))

    assert_nil Share.find_link(mine.token)
    assert Share.find_link(theirs.token), "a link on a page the mover cannot edit is not theirs to switch off"
  end

  test "restricting a page leaves its public link on, unless asked to switch it off" do
    link = Sharing.new(members(:owner), @handbook).create_link
    Sharing.new(members(:owner), @handbook).restrict
    assert Share.find_link(link.token)
    assert Access.new(nil, link: Share.find_link(link.token)).allow?(:view, @handbook.reload)

    Sharing.new(members(:owner), @handbook).open
    Sharing.new(members(:owner), @handbook).restrict(switch_off_links: true)
    assert_nil Share.find_link(link.token)
  end

  test "a restored page whose parent is gone keeps the members it was restricted to" do
    sharing = Sharing.new(members(:owner), @projects)
    sharing.restrict
    sharing.add(members(:editor), "edit")
    @plans.trash
    @projects.trash

    @plans.reload.restore

    assert_nil @plans.reload.parent_id
    assert @plans.restricted?
    assert Access.new(members(:editor)).allow?(:view, @plans)
    assert_not Access.new(members(:viewer)).allow?(:view, @plans)
  end

  test "a page left at the top level when its parent is deleted for good stays restricted" do
    Sharing.new(members(:owner), @projects).restrict
    @plans.trash
    @projects.trash
    @projects.reload.destroy_for_good

    assert @plans.reload.restricted?
    assert_nil @plans.parent_id
    assert_not_includes Access.new(members(:editor)).trashed, @plans
    assert_includes Access.new(members(:owner)).trashed, @plans
  end

  test "a branch open to every member is signalled to everyone; one under a restricted page only to who may see it" do
    Sharing.new(members(:owner), @projects).restrict
    Sharing.new(members(:owner), @projects).add(members(:viewer), "view")

    tree = capture_turbo_stream_broadcasts(Page::Broadcasts::TREE_STREAM) { Page.add(parent: @projects, created_by: members(:owner)) }
    assert_empty tree

    target = Page::Broadcasts.branch_id(@projects)
    %i[owner viewer].each do |member|
      signals = capture_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(member))) { Page.add(parent: @projects, created_by: members(:owner)) }
      assert_equal [ [ "reload_branch", target ] ], signals.map { [ it["action"], it["target"] ] }, member
    end
    assert_no_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(:editor))) do
      Page.add(parent: @projects, created_by: members(:owner))
    end
  end

  test "a change of sharing reloads the page's branch, and a rename reaches only who may see the page" do
    assert_turbo_stream_broadcasts(Page::Broadcasts::TREE_STREAM, count: 2) { Sharing.new(members(:owner), @projects).restrict } # its branch and the shared group

    assert_no_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(:editor))) { @plans.update!(title: "Secret plans") }
    assert_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(:owner)), count: 1) { @plans.update!(title: "Plans") }
  end

  test "a change of sharing reloads every sidebar's shared-with-you group, naming no page" do
    signals = capture_turbo_stream_broadcasts(Page::Broadcasts::TREE_STREAM) { Sharing.new(members(:owner), @plans).restrict }
    assert_includes signals.map { it["target"] }, Page::Broadcasts::SHARED_BRANCH
  end

  test "a change of sharing tells the streams of the tables under the page to check their members" do
    jobs = create_jobs_table(parent: @plans)
    stream = Rows::Write.stream(jobs.table)

    assert_broadcast_on(stream, Page::Broadcasts::RECHECK) { Sharing.new(members(:owner), @projects).restrict }
    assert_broadcast_on(stream, Page::Broadcasts::RECHECK) { Sharing.new(members(:owner), @projects).add(members(:editor), "view") }
    assert_broadcast_on(stream, Page::Broadcasts::RECHECK) { @plans.move_to(parent: nil, sharing_confirmed: true) }
  end
end

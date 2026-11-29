require "test_helper"
require "turbo/broadcastable/test_helper"

# Tree changes send one small signal per branch on the shared tree stream;
# renames go per member, only to members who may see the page.
class PageBroadcastsTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  TREE = Page::Broadcasts::TREE_STREAM

  test "a new page signals its branch, with no content and nothing rendered per member" do
    signals = capture_turbo_stream_broadcasts(TREE) { Page.add(parent: pages(:projects), created_by: members(:owner)) }

    assert_equal [ [ "reload_branch", "page_children_#{pages(:projects).id}" ] ], signals.map { [ it["action"], it["target"] ] }
    assert_empty signals.sole.at("template").inner_html
    assert_no_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(:viewer))) do
      Page.add(created_by: members(:owner), title: "Quiet")
    end
  end

  test "a top-level page signals the top-level branch" do
    signals = capture_turbo_stream_broadcasts(TREE) { Page.add(created_by: members(:owner)) }
    assert_equal "page_children_root", signals.sole["target"]
  end

  test "a move signals the branch it left and the one it joined" do
    signals = capture_turbo_stream_broadcasts(TREE) { pages(:drawings).move_to(parent: pages(:projects)) }

    assert_equal %W[ page_children_#{pages(:plans).id} page_children_#{pages(:projects).id} ], signals.map { it["target"] }
  end

  test "trashing and restoring signal the branch" do
    assert_turbo_stream_broadcasts(TREE, count: 1) { pages(:handbook).trash }
    assert_turbo_stream_broadcasts(TREE, count: 1) { pages(:handbook).restore }
  end

  test "a change under a page in the trash signals nothing" do
    assert_no_turbo_stream_broadcasts(TREE) do
      Page.create!(parent: pages(:old_notes), created_by: members(:owner), title: "Hidden")
    end
  end

  test "a rename updates the name for each active member who may see it, and not a deactivated one" do
    %i[owner editor viewer].each do |member|
      broadcasts = capture_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(member))) do
        pages(:plans).update!(title: "Plans <#{member}>")
      end
      assert_equal "[data-page-name='#{pages(:plans).id}']", broadcasts.sole["targets"]
      assert_equal "Plans &lt;#{member}&gt;", broadcasts.sole.at("template").inner_html
    end
    assert_no_turbo_stream_broadcasts(Page::Broadcasts.stream_for(members(:former))) do
      pages(:plans).update!(title: "Plans again")
    end
  end
end

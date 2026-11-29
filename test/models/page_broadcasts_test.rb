require "test_helper"
require "turbo/broadcastable/test_helper"

# Tree changes reach the sidebars of the members who may see them, rendered
# for each member.
class PageBroadcastsTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  ACTIVE = %i[owner editor viewer].freeze

  test "a new page re-renders its branch for every active member, and not for a deactivated one" do
    ACTIVE.each do |member|
      assert_turbo_stream_broadcasts(stream(member), count: 1) do
        Page.add(parent: pages(:projects), created_by: members(:owner), title: "Budget #{member}")
      end
    end
    assert_no_turbo_stream_broadcasts(stream(:former)) do
      Page.add(created_by: members(:owner), title: "Quiet")
    end
  end

  test "the branch is rendered for the member: a viewer gets no editing controls" do
    viewer = capture_turbo_stream_broadcasts(stream(:viewer)) { Page.add(created_by: members(:owner), title: "Budget") }
    editor = capture_turbo_stream_broadcasts(stream(:editor)) { Page.add(created_by: members(:owner), title: "Costs") }

    assert_equal "page_children_root", viewer.sole["target"]
    assert_includes viewer.sole.to_html, "Budget"
    assert_not_includes viewer.sole.to_html, "Add a page inside"
    assert_includes editor.sole.to_html, "Add a page inside"
  end

  test "a rename updates the name wherever it is shown" do
    broadcasts = capture_turbo_stream_broadcasts(stream(:viewer)) { pages(:plans).update!(title: "Plans <2027>") }

    assert_equal "[data-page-name='#{pages(:plans).id}']", broadcasts.sole["targets"]
    assert_equal "Plans &lt;2027&gt;", broadcasts.sole.at("template").inner_html
  end

  test "a move re-renders the branch it left and the one it joined" do
    broadcasts = capture_turbo_stream_broadcasts(stream(:editor)) do
      pages(:drawings).move_to(parent: pages(:projects))
    end

    assert_equal %W[ page_children_#{pages(:plans).id} page_children_#{pages(:projects).id} ], broadcasts.map { it["target"] }
  end

  test "trashing and restoring re-render the branch" do
    assert_turbo_stream_broadcasts(stream(:viewer), count: 1) { pages(:handbook).trash }
    assert_turbo_stream_broadcasts(stream(:viewer), count: 1) { pages(:handbook).restore }
  end

  test "a change inside the trash is told to nobody" do
    assert_no_turbo_stream_broadcasts(stream(:owner)) do
      Page.create!(parent: pages(:old_notes), created_by: members(:owner), title: "Hidden")
    end
  end

  private
    def stream(member) = Page::Broadcasts.stream_for(members(member))
end

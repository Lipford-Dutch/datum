require "test_helper"

# A mention refers to the member, so it reads as their name now; one of a
# member who cannot see the page is refused, in a comment and in a body.
class MentionsTest < ActiveSupport::TestCase
  setup do
    @page = pages(:handbook)
  end

  test "a mention stores the member and shows their current name after a rename" do
    comment = comment!(members(:editor), @page, "<p>Over to #{mention(members(:viewer))}</p>")
    assert_equal [ members(:viewer) ], comment.reload.mentioned

    members(:viewer).update!(name: "Vera Valdez")
    html = Comment.find(comment.id).body.to_s
    assert_includes html, "@Vera Valdez"
    assert_not_includes html, "Vera Viewer"
  end

  test "a forged mention of a member who cannot see the page is refused" do
    Sharing.new(members(:owner), @page).restrict
    result = Comments::Write.new(members(:owner)).create(@page, "<p>Hey #{mention(members(:viewer))}</p>")
    assert_equal [ "Vera Viewer cannot see this page, so they cannot be mentioned here." ], result.problems
    assert_equal 0, Comment.count

    deactivated = Comments::Write.new(members(:owner)).create(pages(:projects), "<p>#{mention(members(:former))}</p>")
    assert_equal [ "Fran Former cannot see this page, so they cannot be mentioned here." ], deactivated.problems
  end

  test "a page body refuses a forged mention too, and notifies a member newly mentioned" do
    Current.session = members(:editor).sessions.create!
    assert_not pages(:projects).update_body("<p>#{mention(members(:former))}</p>", version: 0)
    assert_match "cannot be mentioned here", pages(:projects).errors.full_messages.to_sentence

    page = pages(:handbook)
    assert page.update_body("<p>For #{mention(members(:viewer))}</p>", version: 0)
    assert_equal [ "mention" ], Notification.where(member: members(:viewer)).pluck(:kind)
    assert page.update_body("<p>Still for #{mention(members(:viewer))}</p>", version: 1)
    assert_equal 1, Notification.where(member: members(:viewer)).count, "not again for a mention already there"
  ensure
    Current.reset
  end

  test "a mention already there does not stop a save after its member lost access" do
    Current.session = members(:owner).sessions.create!
    page = pages(:handbook)
    assert page.update_body("<p>For #{mention(members(:viewer))}</p>", version: 0)
    comment = comment!(members(:owner), page, "<p>Hi #{mention(members(:viewer))}</p>")
    Sharing.new(members(:owner), page).restrict

    assert page.update_body("<p>Still for #{mention(members(:viewer))}</p>", version: 1)
    assert Comments::Write.new(members(:owner)).update(comment, "<p>Hello #{mention(members(:viewer))}</p>").ok?
    assert_not Comments::Write.new(members(:owner)).create(page, "<p>#{mention(members(:viewer))}</p>").ok?
  ensure
    Current.reset
  end

  test "typing @ offers only the members who may view the page" do
    Sharing.new(members(:owner), @page).tap { it.restrict }.add(members(:viewer), "view")
    assert_equal [ "Olive Owner", "Vera Viewer" ], Mentions.offer(@page, "").map(&:name)
    assert_equal [ "Vera Viewer" ], Mentions.offer(@page, "ver").map(&:name)
    assert_equal [], Mentions.offer(@page, "%").map(&:name)
  end
end

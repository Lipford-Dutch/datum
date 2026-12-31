require "test_helper"

# Comments go through Comments::Write, which asks Access: any member who may
# view a page may comment, the author edits, the author or an owner deletes.
class CommentsWriteTest < ActiveSupport::TestCase
  setup do
    @page = pages(:handbook)
  end

  test "a viewer can comment on a page they cannot edit" do
    assert_not Access.new(members(:viewer)).allow?(:edit, @page)

    comment = comment!(members(:viewer), @page, "<p>Looks <strong>good</strong></p>")
    assert_equal members(:viewer), comment.member
    assert_equal [ comment ], @page.comments.to_a
    assert_includes comment.body.to_s, "<strong>good</strong>"
  end

  test "a member who cannot view the page cannot comment on it" do
    sharing = Sharing.new(members(:owner), @page)
    sharing.restrict
    assert_raises(Access::Denied) { Comments::Write.new(members(:editor)).create(@page, "<p>Hi</p>") }
    assert_raises(Access::Denied) { Comments::Write.new(members(:former)).create(pages(:projects), "<p>Hi</p>") }
    assert_raises(Access::Denied) { Comments::Write.new(members(:owner)).create(pages(:old_notes), "<p>Hi</p>") }
    assert_equal 0, Comment.count
  end

  test "an empty comment, a file or an image is refused with a sentence" do
    write = Comments::Write.new(members(:editor))
    assert_equal [ "Write something before posting." ], write.create(@page, "<p> </p>").problems
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "a.txt")
    attached = %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
    assert_equal [ "Comments cannot hold files or images." ], write.create(@page, "<p>See #{attached}</p>").problems
    assert_equal [ "Comments cannot hold files or images." ], write.create(@page, %(<p>See <img src="https://example.com/a.png"></p>)).problems

    named = %(<action-text-attachment sgid="#{@page.to_sgid(for: ActionText::Attachable::LOCATOR_NAME)}"></action-text-attachment>)
    assert_equal [ "Comments cannot hold files or images." ], write.create(@page, "<p>See #{named}</p>").problems, "a signed id of something that is no attachment (#240)"
    assert_equal 0, Comment.count
  end

  test "the author edits their comment; no one else can" do
    comment = comment!(members(:editor), @page)
    assert_raises(Access::Denied) { Comments::Write.new(members(:owner)).update(comment, "<p>Mine now</p>") }
    assert_raises(Access::Denied) { Comments::Write.new(members(:viewer)).update(comment, "<p>Mine now</p>") }

    result = Comments::Write.new(members(:editor)).update(comment, "<p>Better</p>")
    assert result.ok?
    assert_includes comment.reload.body.to_s, "Better"
    assert comment.edited?
  end

  test "the author or an owner deletes a comment, which then reads as deleted; a viewer cannot delete someone else's" do
    comment = comment!(members(:editor), @page, "<p>Secret plans</p>")
    assert_raises(Access::Denied) { Comments::Write.new(members(:viewer)).delete(comment) }
    assert_not comment.reload.deleted?

    assert Comments::Write.new(members(:owner)).delete(comment).ok?
    comment.reload
    assert comment.deleted?
    assert_not_includes comment.body.to_s, "Secret plans"
    assert_equal [ comment ], @page.comments.to_a, "it keeps its place in the list"
    refused = Comments::Write.new(members(:editor)).update(comment, "<p>Back</p>")
    assert_equal [ "This comment was deleted, so your changes are not saved. Copy what you want to keep." ], refused.problems
    assert_not_includes Comment.find(comment.id).body.to_s, "Back"

    own = comment!(members(:viewer), @page)
    assert Comments::Write.new(members(:viewer)).delete(own).ok?
  end

  test "comments are a flat list, oldest first" do
    first = comment!(members(:editor), @page, "<p>One</p>")
    second = comment!(members(:viewer), @page, "<p>Two</p>")
    assert_equal [ first, second ], @page.comments.to_a
  end

  test "deleting a table for good takes its rows' comments and notifications" do
    jobs = create_jobs_table
    comment!(members(:editor), jobs.roof, "<p>Hi #{mention(members(:owner))}</p>")
    assert_equal 1, Notification.count
    jobs.table.trash
    jobs.table.destroy_for_good
    assert_equal 0, Comment.count
    assert_equal 0, Notification.count
    assert_equal 0, ActionText::RichText.where(record_type: "Comment").count
  end
end

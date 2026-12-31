require "test_helper"

# What the form of an old comment says it cannot keep (#282).
class CommentsNotKeptTest < ActiveSupport::TestCase
  setup do
    @comment = Comments::Write.new(members(:editor)).create(pages(:handbook), "<p>Before</p>").comment
    table = Page.add_table(created_by: members(:owner), title: "Jobs")
    @view = tag(Views::Edit.new(members(:owner), table).create("name" => "Open").view)
    @blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "plan.txt")
    @file = tag(@blob)
  end

  test "words and mentions are kept, and nothing is said" do
    assert_nil said("<p>Before</p>")
    assert_nil said("<p>Hi #{tag(members(:owner))} and #{tag(members(:viewer))}</p><ul><li>a</li></ul>")
    assert_nil said("")
    assert_nil Comments::NotKept.sentence(Comment.new)
  end

  test "each kind has its words" do
    other = '<action-text-attachment content-type="image/png" url="https://outside.test/a.png"></action-text-attachment>'
    {
      @file => "This comment has a file that cannot be kept when you edit it here. Saving removes it.",
      @file * 2 => "This comment has files that cannot be kept when you edit it here. Saving removes them.",
      @view => "This comment has an embedded view that cannot be kept when you edit it here. Saving removes it.",
      @view * 3 => "This comment has embedded views that cannot be kept when you edit it here. Saving removes them.",
      "#{@view} #{@file}#{tag(members(:owner))}" => "This comment has a file and an embedded view that cannot be kept when you edit it here. Saving removes them.",
      other * 2 => "This comment has something that cannot be kept when you edit it here. Saving removes it.",
      '<img src="https://outside.test/a.png">' => "This comment has something that cannot be kept when you edit it here. Saving removes it.",
      "#{other}#{@file}" => "This comment has a file and something else that cannot be kept when you edit it here. Saving removes them."
    }.each { |html, sentence| assert_equal sentence, said("<p>Before</p>#{html}") }
  end

  test "one with nothing else asks for words, for an empty comment is not saved" do
    mention = tag(members(:owner))
    { @file => "a file", "<p> </p>#{@view}" => "an embedded view", '<img src="https://outside.test/a.png">' => "something" }.each do |html, named|
      assert_equal "This comment has #{named} that cannot be kept when you edit it here. Write something to save without it, or cancel to keep it.", said(html)
    end
    assert_match(/ Write something to save without them, or cancel to keep them\.\z/, said(@file * 2))
    assert_match(/ Saving removes it\.\z/, said("<p>#{mention}</p>#{@file}"))
  end

  test "a deleted file or view is named as one that is there" do
    before = [ @file, @view ].map { said(it) }
    @blob.destroy!
    View.find_by!(name: "Open").destroy!
    assert_equal before, [ @file, @view ].map { said(it) }
  end

  test "the text as stored counts, not one being sent" do
    said(@file)
    @comment.body = "<p>After</p>"
    assert_match "a file", Comments::NotKept.sentence(@comment)
  end

  private
    def said(html)
      ActionText::RichText.where(record: @comment).update_all(body: html)
      Comments::NotKept.sentence(@comment.reload)
    end

    def tag(thing) = %(<action-text-attachment sgid="#{thing.attachable_sgid}" content-type="#{thing.try(:attachable_content_type) || "text/plain"}"></action-text-attachment>)
end

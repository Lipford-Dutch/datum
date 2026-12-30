require "test_helper"

# A refused comment comes back in its form with the reason and the text. A
# comment holds mentions and no other attachment.
class CommentRefusalsTest < ActionDispatch::IntegrationTest
  setup do
    @page = pages(:handbook)
    @comment = Comments::Write.new(members(:viewer)).create(@page, "<p>Before</p>").comment
    @mention = tag(members(:editor))
    sign_in_as members(:viewer)
  end

  test "a refused comment's form draws every attachment alike" do
    [ "Look here ", "", "#{@mention} " ].each do |text|
      sending.each do |way, send|
        answers = attachments.map do |attachment|
          send.("<p>#{text}#{attachment}</p>")
          assert_response :unprocessable_entity
          assert_includes response.body, "Comments cannot hold files or images."
          assert_includes response.body, text.presence_in([ "Look here " ]) || "This is no longer available."
          response.body
        end
        assert_equal 1, answers.uniq.size, "#{way}, #{text}"
      end
    end
    assert_equal [ @comment ], @page.comments.to_a
    assert_includes @comment.reload.body.to_s, "Before"
  end

  test "a refused comment's form keeps its mentions" do
    sending.each_value do |send|
      send.("<p>Hi #{@mention} #{attachments.first}</p>")
      assert_response :unprocessable_entity
      assert_includes response.body, "@#{members(:editor).name}"
    end
  end

  private
    def sending
      { "a new one" => ->(body) { post page_comments_path(@page, format: :turbo_stream), params: { comment: { body: body } } },
        "an edit" => ->(body) { patch page_comment_path(@page, @comment, format: :turbo_stream), params: { comment: { body: body } } } }
    end

    # A file, a view and a page, each of them open, restricted and deleted; and
    # two tags that name nothing.
    def attachments
      @attachments ||= %i[ open restricted deleted ].flat_map { |state| things(state).map { tag(it) }.tap { destroy_things if state == :deleted } } +
        [ %(<action-text-attachment sgid="made-up"></action-text-attachment>), %(<action-text-attachment content-type="image/png" url="https://outside.test/a.png"></action-text-attachment>) ]
    end

    def things(state)
      owner = members(:owner)
      table = Page.add_table(created_by: owner, title: "Table #{state}")
      view = Views::Edit.new(owner, table).create("name" => "View #{state}").view
      file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "#{state}.txt")
      page = Page.create!(title: "Page #{state}", created_by: owner, body: tag(file))
      [ table, page ].each { Sharing.new(owner, it).restrict } if state == :restricted
      @things = [ file, view, page ]
    end

    def destroy_things = @things.reverse_each(&:destroy!)

    def tag(thing) = %(<action-text-attachment sgid="#{thing.to_sgid(for: ActionText::Attachable::LOCATOR_NAME)}" content-type="image/png" filename="a.png"></action-text-attachment>)
end

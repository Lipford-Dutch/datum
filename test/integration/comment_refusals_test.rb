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
    [ "Look here ", "", "#{@mention} " ].product([ attachments, attachments.map { in_trix(it) } ]).each do |text, forms|
      sending.each do |way, send|
        answers = forms.map do |attachment|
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

  test "each attachment a comment names is read once" do
    file = things(:open).first
    [ 20, 1 + Comments::Write::MAXIMUM_BYTES / tag(file).bytesize ].each do |times|
      [ tag(file), in_trix(tag(file)) ].each do |attachment|
        sending.each do |way, send|
          assert_equal 1, reads_of_files { send.("<p>#{attachment * times}</p>") }, "#{way}, #{times} times"
          assert_response :unprocessable_entity
          assert_includes response.body, times == 20 ? "Comments cannot hold files or images." : "The comment is too long to save"
        end
      end
    end
  end

  test "a file is read once, whatever the number of ids that name it" do
    file = things(:open).first
    tags = 20.times.map { |day| tag(file, sgid: file.to_sgid(for: ActionText::Attachable::LOCATOR_NAME, expires_in: (day + 1).days)) }
    assert_equal 20, tags.uniq.size
    [ tags, tags.map { in_trix(it) } ].each do |attachments|
      sending.each { |way, send| assert_equal 1, reads_of_files { send.("<p>#{attachments.join}</p>") }, way }
    end
  end

  test "an attachment whose description cannot be read is refused as any other (#285)" do
    odd = [ "[1]", "5", '"a"', "true" ].flat_map do |json|
      [ %(data-trix-attachment='#{json}'), %(data-trix-attachment='{"sgid":"#{sgid(members(:editor))}"}' data-trix-attributes='#{json}') ]
    end
    odd.each do |attributes|
      sending.each do |way, send|
        send.("<p>Look here</p><figure #{attributes}></figure>")
        assert_response :unprocessable_entity, "#{way}, #{attributes}"
        assert_includes response.body, "Comments cannot hold files or images."
      end
    end
    assert_equal [ @comment ], @page.comments.to_a
  end

  test "a mention with something else inside its tag is kept as the mention" do
    around = tag(members(:editor), attachments.first)
    [ around, in_trix(around) ].each do |mention|
      sending.each_value do |send|
        send.("<p>Hi #{mention}</p>")
        assert_response :success
        get page_activity_path(@page)
        assert_response :success
        assert_equal [ members(:editor) ], @page.comments.order(:updated_at, :id).last.body.body.attachables
      end
    end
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

    # Attachments of every kind.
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

    def tag(thing, inside = "", sgid: sgid(thing)) = %(<action-text-attachment sgid="#{sgid}" content-type="image/png" filename="a.png">#{inside}</action-text-attachment>)

    # The same tag in the form Trix gives it.
    def in_trix(tag)
      node = Nokogiri::HTML5.fragment(tag).first_element_child
      %(<figure data-trix-attachment="#{ERB::Util.html_escape({ sgid: node["sgid"], contentType: "image/png" }.compact.to_json)}">#{node.inner_html}</figure>)
    end

    def sgid(thing) = thing.to_sgid(for: ActionText::Attachable::LOCATOR_NAME).to_s

    def reads_of_files(&)
      reads = 0
      count = ->(*, query) { reads += 1 if query[:sql].start_with?("SELECT") && query[:sql].include?(%("active_storage_blobs")) }
      ActiveSupport::Notifications.subscribed(count, "sql.active_record", &)
      reads
    end
end

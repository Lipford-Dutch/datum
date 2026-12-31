require "test_helper"

# Comments and the activity panel over HTTP: a viewer comments, a member who
# cannot view the page cannot read, add or be offered on it, and only the
# author or an owner deletes.
class CommentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @row = @jobs.roof
  end

  test "a viewer comments on a row, and the panel shows it with the row's changes" do
    sign_in_as members(:viewer)
    post page_comments_path(@row), params: { comment: { body: "<p>When does this start?</p>" } }
    comment = Comment.last
    assert_redirected_to page_path(@row, anchor: "comment_#{comment.id}")

    get page_path(@row)
    assert_select "#activity .comment__author", "Vera Viewer"
    assert_select "#activity .comment__body", /When does this start\?/
    assert_select "#activity .activity__sentence", text: "Olive Owner set Status to Open"
    assert_select "#activity form.comment-form lexxy-editor lexxy-prompt[trigger='@'][src='#{page_mentions_path(@row)}']"
    assert_select "#activity a", text: "Edit"
  end

  test "a viewer edits and deletes their own comment, and no one else's (#54 keeps viewers commenting)" do
    mine = comment!(members(:viewer), @row, "<p>Mine</p>")
    theirs = comment!(members(:editor), @row, "<p>Theirs</p>")
    sign_in_as members(:viewer)
    patch page_comment_path(@row, mine), params: { comment: { body: "<p>Mine, changed</p>" } }
    assert_match "Mine, changed", mine.reload.body.to_s
    delete page_comment_path(@row, theirs)
    assert_response :not_found
    assert_not theirs.reload.deleted?
    delete page_comment_path(@row, mine)
    assert mine.reload.deleted?
  end

  test "posting from the panel answers with a fresh box and a reload of the list" do
    sign_in_as members(:editor)
    post page_comments_path(@row), params: { comment: { body: "<p>Done soon</p>" } }, as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action=replace][target='comment_form_#{@row.id}']"
    assert_select "turbo-stream[action=reload_frame][target='activity_list_#{@row.id}']"

    post page_comments_path(@row), params: { comment: { body: "<p> </p>" } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_match "Write something before posting.", response.body
  end

  test "comments only shows the comments, oldest first; all activity is newest first" do
    first = comment!(members(:editor), @row, "<p>First</p>")
    Rows::Write.new(members(:editor)).update(@row, { @jobs.price.key => "5" })
    second = comment!(members(:viewer), @row, "<p>Second</p>")
    sign_in_as members(:viewer)

    get page_activity_path(@row, filter: "comments")
    assert_equal [ "comment_#{first.id}", "comment_#{second.id}" ], css_select("turbo-frame.comment").map { it["id"] }
    assert_select ".activity__entry--change", 0
    assert_select "a[aria-current]", "Comments only"

    get page_activity_path(@row)
    ids = css_select(".activity__entry").map { it.at_css("turbo-frame")&.[]("id") || it.at_css(".activity__sentence").text }
    assert_equal [ "comment_#{second.id}", "Eddie Editor changed Price from $1,200.00 to $5.00", "comment_#{first.id}" ], ids.first(3)
  end

  test "the viewer cannot delete or edit the editor's comment; the editor edits, an owner deletes" do
    comment = comment!(members(:editor), @row, "<p>Mine</p>")
    sign_in_as members(:viewer)
    delete page_comment_path(@row, comment)
    assert_response :not_found
    get edit_page_comment_path(@row, comment)
    assert_response :not_found
    patch page_comment_path(@row, comment), params: { comment: { body: "<p>Theirs</p>" } }
    assert_response :not_found
    assert_not comment.reload.deleted?
    get page_path(@row)
    assert_select "#comment_#{comment.id} button", text: "Delete", count: 0

    sign_in_as members(:editor)
    get edit_page_comment_path(@row, comment)
    assert_select "turbo-frame#comment_#{comment.id} lexxy-editor"
    patch page_comment_path(@row, comment), params: { comment: { body: "<p>Mine, edited</p>" } }, as: :turbo_stream
    assert_select "turbo-stream[action=replace][target='comment_#{comment.id}']"
    assert_includes comment.reload.body.to_s, "Mine, edited"

    sign_in_as members(:owner)
    delete page_comment_path(@row, comment), as: :turbo_stream
    assert_response :success
    assert_match Comment::DELETED, response.body
    get page_activity_path(@row)
    assert_select "#comment_#{comment.id} .comment__deleted", Comment::DELETED
  end

  test "a comment on its own answers as its editor does wherever the page may not be seen" do
    comment = comment!(members(:editor), @row, "<p>Private talk</p>")
    both = [ page_comment_path(@row, comment), edit_page_comment_path(@row, comment) ]
    refused = lambda do |paths, status|
      paths.each do |path|
        get path
        assert_response status, path
        assert_no_match "Private talk", response.body
      end
    end

    refused.(both, :redirect) # signed out
    assert_redirected_to new_session_path
    link = Sharing.new(members(:owner), @jobs.table).create_link
    get public_page_path(@row, token: link.token)
    assert_response :success
    refused.(both, :redirect) # the same visitor, through a public link

    reset!
    sign_in_as members(:editor)
    get both.first
    assert_response :success
    both.product([ "application/json", "text/vnd.turbo-stream.html" ]).each do |path, type|
      get path, headers: { "Accept" => type }
      assert_response :not_acceptable, "#{path} #{type}"
    end
    [ @jobs.fence, @jobs.table, pages(:handbook) ].each do |other| # its number under another page
      refused.([ page_comment_path(other, comment), edit_page_comment_path(other, comment) ], :not_found)
    end
    refused.([ page_comment_path(@row, comment.id + 1000), edit_page_comment_path(@row, comment.id + 1000) ], :not_found)

    Sharing.new(members(:owner), @jobs.table).restrict # its author has lost the table
    refused.(both, :not_found)
  end

  test "a comment on its own says what the list says of it, to a viewer too, and deleted as well" do
    comment = comment!(members(:editor), @row, "<p>In the list</p>")
    [ :editor, :viewer, :owner ].each do |name|
      sign_in_as members(name)
      2.times do |deleted|
        Comments::Write.new(members(:owner)).delete(comment) if deleted == 1 && name == :owner
        get page_activity_path(@row)
        listed = css_select("#comment_#{comment.id}").first
        get page_comment_path(@row, comment)
        shown = Nokogiri::HTML5.fragment(response.body)
        [ listed, shown ].each { |part| part.css("input[name=authenticity_token]").each(&:remove) }
        assert_equal listed.to_html.squish, shown.to_html.squish
      end
    end
    assert_no_match "In the list", response.body
    assert_match Comment::DELETED, response.body
  end

  test "a member who cannot view the page cannot read, add, or be offered on its comments" do
    comment!(members(:owner), @row, "<p>Private talk</p>")
    Sharing.new(members(:owner), @jobs.table).restrict
    sign_in_as members(:editor)

    get page_activity_path(@row)
    assert_response :not_found
    post page_comments_path(@row), params: { comment: { body: "<p>Let me in</p>" } }
    assert_response :not_found
    get page_mentions_path(@row)
    assert_response :not_found
    assert_equal 1, Comment.count

    sign_in_as members(:owner)
    get page_mentions_path(@row, filter: "")
    assert_select "lexxy-prompt-item", 1
    assert_select "lexxy-prompt-item[search='Olive Owner'][sgid]"
  end

  test "the table page shows the table's own log" do
    add_field(@jobs.table, "Crew", "text")
    sign_in_as members(:viewer)
    get page_path(@jobs.table)
    assert_select "#activity .activity__sentence", text: "Olive Owner added the field Crew (Text)"
  end

  test "a public page shows a mention without the member's name" do
    pages(:handbook).update!(body: "<p>Ask #{mention(members(:editor))}</p>")
    link = Sharing.new(members(:owner), pages(:handbook)).create_link
    get public_link_page_path(token: link.token)
    assert_response :success
    assert_match "@member", response.body
    assert_no_match "Eddie", response.body
  end
end

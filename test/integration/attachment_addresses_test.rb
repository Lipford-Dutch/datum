require "test_helper"

# An attachment tag's address is written by datum from the file it names
# (AttachmentTags), on saving and when filling the editor, so pages keep
# their pictures when datum moves to another address.
class AttachmentAddressesTest < ActionDispatch::IntegrationTest
  EARLIER = "http://192.0.2.10:3000/rails/active_storage/blobs/redirect/abc/roof.png"

  setup do
    @page = pages(:handbook)
    @blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture_icon, filename: "roof.png", content_type: "image/png")
    pages(:projects).update!(body: tag_for(@blob)) # held by a page the member may view
    @own = rails_blob_path(@blob, only_path: true)
  end

  test "a saved body holds datum's own address for a file, with no host, and keeps its caption" do
    sign_in_as members(:editor)
    [ EARLIER, "/elsewhere.png", nil ].each do |address|
      save_body tag_for(@blob, url: address, caption: "The roof", content: "<b>x</b>")
      assert_response :success
      node = stored_tag
      assert_equal @own, node["url"]
      assert_equal "The roof", node["caption"]
      assert_nil node["content"]
    end
  end

  test "a mention, an embedded view and a file deleted since are stored without an address or a copy of their card" do
    view = Page.add_table(created_by: members(:owner), title: "Jobs").views.first
    gone = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "gone.png", content_type: "image/png")
    @page.update!(body: tag_for(gone))
    sgid = gone.attachable_sgid
    ActiveStorage::Attachment.where(blob_id: gone.id).delete_all
    gone.reload.destroy!
    sign_in_as members(:editor)

    [ members(:viewer).attachable_sgid, view.attachable_sgid, sgid ].each do |each|
      @page.update_columns(body_version: @page.reload.body_version)
      save_body %(#{tag_with(sgid, url: EARLIER)}#{tag_with(each, url: EARLIER, content: "<b>x</b>")})
      assert_response :success
      assert_no_match(/url=|content="/, Page.find(@page.id).body.body.to_html)
    end
  end

  test "a body stored under an earlier address fills the editor with the current one, and is not changed by it" do
    @page.update!(body: tag_for(@blob, url: EARLIER))
    sign_in_as members(:editor)
    get page_path(@page, edit: "body")
    assert_response :success
    value = css_select("lexxy-editor.page-body").first["value"]
    assert_includes value, %(url="#{@own}")
    assert_not_includes value, "192.0.2.10"
    assert_equal EARLIER, stored_tag["url"]
  end

  test "the API and MCP store the same address" do
    _, secret = create_agent(members(:editor))
    html = tag_for(@blob, url: EARLIER, content: "<b>x</b>")
    headers = { "Authorization" => "Bearer #{secret}" }
    put "/api/v1/pages/#{@page.id}/body", params: { html: html }, headers: headers, as: :json
    assert_response :success
    assert_equal @own, stored_tag["url"]
    assert_nil stored_tag["content"]

    patch "/api/v1/pages/#{@page.id}", params: { body: { html: html } }, headers: headers, as: :json
    assert_response :success
    assert_equal @own, stored_tag["url"]

    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call",
      params: { name: "update_page_body", arguments: { id: @page.id, html: html } } }, headers: headers.merge("Accept" => "application/json, text/event-stream"), as: :json
    assert_response :success
    assert_not response.parsed_body.dig("result", "isError"), response.body
    assert_equal @own, stored_tag["url"]
    assert_nil stored_tag["content"]
  end

  test "a direct save without a session stores the same address" do
    assert @page.update_body(tag_for(@blob, url: EARLIER), version: @page.body_version, session: nil, member: members(:editor))
    assert_equal @own, stored_tag["url"]
  end

  test "a comment's mention is stored and edited without an address" do
    mention = tag_with(members(:viewer).attachable_sgid, url: EARLIER, content: "<b>x</b>")
    comment = Comments::Write.new(members(:editor)).create(@page, "<p>Hi #{mention}</p>").comment
    assert_no_match(/url=|content="/, comment.reload.body.body.to_html)
    comment.update!(body: "<p>Hi #{mention}</p>")
    sign_in_as members(:editor)
    get edit_page_comment_path(@page, comment)
    assert_response :success
    assert_not_includes response.body, "192.0.2.10"
  end

  test "a file is found by its attachment's signed id, by whoever may see it" do
    sign_in_as members(:editor)
    get attached_file_path(sgid: @blob.attachable_sgid)
    assert_redirected_to @own
    follow_redirect!
    assert_response :success

    [ "forged", members(:viewer).attachable_sgid ].each do |sgid|
      get attached_file_path(sgid: sgid)
      assert_response :not_found
    end

    Sharing.new(members(:owner), pages(:projects)).restrict
    get attached_file_path(sgid: @blob.attachable_sgid)
    assert_response :not_found
  end

  test "asked as JSON, it says whether the file could be saved in a page" do
    get attached_file_path(sgid: @blob.attachable_sgid, format: :json)
    assert_response :unauthorized

    sign_in_as members(:editor)
    get attached_file_path(sgid: @blob.attachable_sgid, format: :json)
    assert_response :no_content

    unheld = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "unheld.png", content_type: "image/png")
    [ "forged", members(:viewer).attachable_sgid, unheld.attachable_sgid ].each do |sgid|
      get attached_file_path(sgid: sgid, format: :json)
      assert_response :not_found
    end
    unheld.update!(metadata: unheld.metadata.merge(Page::Body::UPLOADED_IN => members(:editor).sessions.last.id))
    get attached_file_path(sgid: unheld.attachable_sgid, format: :json)
    assert_response :no_content

    Sharing.new(members(:owner), pages(:projects)).restrict
    get attached_file_path(sgid: @blob.attachable_sgid, format: :json)
    assert_response :not_found
  end

  test "signed out, a file's address leads to signing in, not back to a bare file" do
    get attached_file_path(sgid: @blob.attachable_sgid)
    assert_redirected_to new_session_path
    sign_in_as members(:editor)
    assert_redirected_to root_url
  end

  private
    def file_fixture_icon = Rails.root.join("public/icon.png").open

    def tag_for(blob, **attributes) = tag_with(blob.attachable_sgid, "content-type": blob.content_type, **attributes)

    def tag_with(sgid, **attributes)
      given = { sgid: sgid, **attributes }.compact.map { |name, value| %(#{name}="#{ERB::Util.html_escape(value)}") }
      "<action-text-attachment #{given.join(" ")}></action-text-attachment>"
    end

    def stored_tag
      Nokogiri::HTML5.fragment(Page.find(@page.id).body.body.to_html).at_css("action-text-attachment")
    end

    def save_body(html)
      patch page_body_path(@page), params: { page: { body: html, body_version: Page.find(@page.id).body_version } }, as: :json
    end
end

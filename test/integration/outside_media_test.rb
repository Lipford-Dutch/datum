require "test_helper"

# Reading a page or a comment loads nothing from another site: a sentence
# stands in its place, the words and what is stored stay (OutsideMedia).
class OutsideMediaTest < ActionDispatch::IntegrationTest
  AWAY = "https://pictures.example.invalid/roof"

  setup do
    @page = pages(:handbook)
    @blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "roof.png", content_type: "image/png")
    sign_in_as members(:editor)
  end

  test "each kind of thing from another site is a sentence, and the words around it stay" do
    gone = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "gone.png", content_type: "image/png")
    sgid = gone.attachable_sgid
    gone.destroy!
    { %(<action-text-attachment content-type="image/png" url="#{AWAY}.png"></action-text-attachment>) => OutsideMedia::PICTURE,
      %(<action-text-attachment sgid="#{sgid}" content-type="image/png" url="#{AWAY}.png"></action-text-attachment>) => OutsideMedia::PICTURE,
      %(<action-text-attachment content-type="text/html" content="&lt;img src='#{AWAY}.png'&gt;"></action-text-attachment>) => OutsideMedia::PICTURE,
      %(<img src="#{AWAY}.png">) => OutsideMedia::PICTURE,
      %(<img src="//pictures.example.invalid/roof.png">) => OutsideMedia::PICTURE,
      %(<img src="/\\pictures.example.invalid/roof.png">) => OutsideMedia::PICTURE,
      %(<video src="#{AWAY}.mp4" controls></video>) => OutsideMedia::OTHER,
      %(<video controls><source src="#{AWAY}.mp4"></video>) => OutsideMedia::OTHER,
      %(<audio src="#{AWAY}.mp3"></audio>) => OutsideMedia::OTHER,
      %(<video poster="#{AWAY}.png" controls><source src="#{AWAY}.mp4"><source src="#{AWAY}.webm"><img src="#{AWAY}.png"></video>) => OutsideMedia::OTHER,
      %(<video src="/clip.mp4" poster="#{AWAY}.png" controls></video>) => nil,
      %(<embed src="#{AWAY}.pdf">) => OutsideMedia::OTHER,
      %(<iframe src="#{AWAY}"></iframe>) => nil,
      %(<object data="#{AWAY}"></object>) => nil,
      %(<img srcset="#{AWAY}.png 2x">) => nil,
      %(<p style="background-image: url(#{AWAY}.png)">Styled</p>) => nil
    }.each do |html, sentence|
      drawn = read("<p>Before</p>#{html}<p>After</p>")
      assert_no_match(/example\.invalid/, drawn.inner_html, html)
      assert_includes drawn.text, sentence, html if sentence
      assert_equal %w[Before After], [ drawn.css("p").first.text, drawn.css("p").last.text ]
      assert_includes ActionText::RichText.find_by(record: @page).body.to_html, "example.invalid", "what is stored stays"
    end
  end

  test "datum's own pictures, and one written out in the text, are drawn" do
    drawn = read(%(<action-text-attachment sgid="#{@blob.attachable_sgid}" content-type="image/png"></action-text-attachment><img src="/icon.png"><p style="color: red">Red</p>))
    assert_equal(Datum.previews? ? 2 : 1, drawn.css("img").size)
    assert_empty drawn.css(".embed__placeholder")
    assert_match(/color/, drawn.at_css("p")["style"])
  end

  test "a comment, and a page through a public link, are read the same way" do
    comment = Comments::Write.new(members(:editor)).create(@page, "<p>Hi</p>").comment
    ActionText::RichText.where(record: comment).update_all(body: %(<p>Hi</p><img src="#{AWAY}.png">))
    read(%(<p>Plan</p><img src="#{AWAY}.png">))
    assert_select ".comment__body", text: /Hi\s*#{Regexp.escape(OutsideMedia::PICTURE)}/

    token = Sharing.new(members(:owner), @page).create_link.token
    delete session_path
    get public_link_page_path(token: token)
    assert_response :success
    assert_select ".page-body", text: /Plan\s*#{Regexp.escape(OutsideMedia::PICTURE)}/
    assert_not_includes response.body, "example.invalid"
  end

  test "HTML kept as an attachment is a sentence through a public link, and the page opens" do
    read(%(<p>Plan</p><action-text-attachment content-type="text/html" content="&lt;b&gt;Old&lt;/b&gt;&lt;img src='#{AWAY}.png'&gt;"></action-text-attachment><p>After</p>))
    token = Sharing.new(members(:owner), @page).create_link.token
    delete session_path
    get public_link_page_path(token: token)
    assert_response :success
    assert_select ".page-body .embed__placeholder", text: "This is no longer available."
    assert_select ".page-body", text: /Plan.*After/m
    assert_not_includes response.body, "example.invalid"
  end

  test "the API and MCP answer a body the same way" do
    read(%(<p>Plan <a href="#{AWAY}">there</a></p><img src="#{AWAY}.png"><video src="#{AWAY}.mp4"></video><svg><image href="#{AWAY}.png"/></svg><link rel="stylesheet" href="#{AWAY}.css"><p style="background: url(#{AWAY}.png)">After</p>))
    _, secret = create_agent(members(:editor))
    headers = { "Authorization" => "Bearer #{secret}" }
    [ body_from_api(headers), body_from_mcp(headers) ].each do |body|
      drawn = Nokogiri::HTML5.fragment(body["html"])
      assert_equal AWAY, drawn.at_css("a")["href"], "a link stays"
      drawn.at_css("a").remove
      assert_not_includes drawn.to_html, "example.invalid"
      assert_includes body["text"], OutsideMedia::PICTURE
      assert_includes body["text"], OutsideMedia::OTHER
      assert_match(/Plan there.*After/m, body["text"])
    end
  end

  private
    def body_from_api(headers)
      get "/api/v1/pages/#{@page.id}", headers: headers
      assert_response :success
      response.parsed_body.dig("data", "body")
    end

    def body_from_mcp(headers)
      post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "read_page", arguments: { id: @page.id } } },
        headers: headers.merge("Accept" => "application/json, text/event-stream"), as: :json
      assert_response :success
      response.parsed_body.dig("result", "structuredContent", "data", "body")
    end

    # The body as it is drawn, stored as it is without the editor.
    def read(html)
      @page.update!(body: "<p>x</p>") unless @page.rich_text_body
      ActionText::RichText.where(record: @page).update_all(body: html)
      get page_path(@page)
      assert_response :success
      css_select(".page-body .lexxy-content").first
    end
end

require "test_helper"

# What a stored text may carry (BodyMarkup), whichever way it is saved: no
# address a browser would fetch that datum did not write.
class BodyMarkupTest < ActionDispatch::IntegrationTest
  AWAY = "https://pictures.example.invalid/roof.png"

  setup do
    @page = pages(:handbook)
    @blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "roof.png", content_type: "image/png")
    pages(:projects).update!(body: tag)
    @headers = { "Authorization" => "Bearer #{create_agent(members(:editor)).last}" }
    sign_in_as members(:editor)
  end

  test "a file's tag keeps none of these, on any way in" do
    %w[ src href data-src preview-src poster srcset style content background data-controller onerror ].each do |name|
      each_way_in(%(<p>Words</p>#{tag(name => name == "style" ? "background: url(#{AWAY})" : AWAY)})) do |way, stored|
        node = stored.at_css("action-text-attachment")
        assert_nil node[name], "#{way}: #{name}"
        assert_equal rails_blob_path(@blob, only_path: true), node["url"], way
        assert_not_includes stored.to_html, "example.invalid", "#{way}: #{name}"
      end
    end
  end

  test "a caption is words, kept as they were written" do
    save_in_app tag("caption" => %(<img src="#{AWAY}">))
    assert_equal %(<img src="#{AWAY}">), stored.at_css("action-text-attachment")["caption"]
    get page_path(@page)
    assert_empty css_select(".page-body img[src*='example.invalid']")
    assert_select ".page-body figcaption", text: /<img src=/
  end

  test "nothing that loads by itself is stored, on any way in, and the words around it are" do
    [ %(<img src="#{AWAY}">), %(<img srcset="#{AWAY} 2x">), %(<picture><source srcset="#{AWAY}"><img src="#{AWAY}"></picture>),
      %(<video src="#{AWAY}" poster="#{AWAY}"></video>), %(<audio src="#{AWAY}"></audio>), %(<embed src="#{AWAY}">),
      %(<object data="#{AWAY}"></object>), %(<iframe src="#{AWAY}"></iframe>), %(<svg><image href="#{AWAY}"/></svg>),
      %(<link rel="stylesheet" href="#{AWAY}">), %(<input type="image" src="#{AWAY}">),
      %(<p style="background-image: url(#{AWAY})">Styled</p>), %(<p background="#{AWAY}">Old</p>), %(<p data-src="#{AWAY}">Lazy</p>)
    ].each do |html|
      each_way_in("<p>Before</p>#{html}<p>After</p>") do |way, stored|
        assert_not_includes stored.to_html, "example.invalid", "#{way}: #{html}"
        assert_equal %w[Before After], [ stored.css("p").first.text, stored.css("p").last.text ], "#{way}: #{html}"
      end
    end
  end

  test "what the editor writes stays as it was" do
    html = %(<h2>One</h2><p><strong>b</strong> <a href="https://example.com/a?b=1" title="t">link</a> <mark style="color: var(--highlight-1); background-color: red">m</mark></p>) +
      %(<ol start="3"><li value="3">x</li></ol><pre data-language="ruby" data-highlight-language="ruby">puts 1</pre><figure class="table"><table><tbody><tr><td colspan="2">c</td></tr></tbody></table></figure><hr>)
    save_in_app html
    assert_equal Nokogiri::HTML5.fragment(html).to_html, stored.to_html
  end

  test "a comment stores none of these either, and still refuses a picture" do
    comment = Comments::Write.new(members(:editor)).create(@page, %(<p style="background: url(#{AWAY})" data-src="#{AWAY}">Hi</p><link rel="stylesheet" href="#{AWAY}">)).comment
    assert_equal "<p>Hi</p>", comment.reload.body.body.to_html
    result = Comments::Write.new(members(:editor)).update(comment, %(<p>Hi</p><img src="#{AWAY}">))
    assert_equal [ "Comments cannot hold files or images." ], result.problems
  end

  private
    def tag(attributes = {})
      given = { "sgid" => @blob.attachable_sgid, "content-type" => "image/png", **attributes }.map { |name, value| %(#{name}="#{ERB::Util.html_escape(value)}") }
      "<action-text-attachment #{given.join(" ")}></action-text-attachment>"
    end

    # Saves html by the editor's address, the API's two and MCP's, and yields
    # what each stored. (Making a page takes no body.)
    def each_way_in(html)
      { "the app" => -> { save_in_app(html) },
        "the API" => -> { put "/api/v1/pages/#{@page.id}/body", params: { html: html }, headers: @headers, as: :json },
        "the API's page" => -> { patch "/api/v1/pages/#{@page.id}", params: { body: { html: html } }, headers: @headers, as: :json },
        "MCP" => -> { post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "update_page_body", arguments: { id: @page.id, html: html } } },
          headers: @headers.merge("Accept" => "application/json, text/event-stream"), as: :json }
      }.each do |way, save|
        Page.find(@page.id).update!(body: "<p>Earlier</p>")
        save.call
        assert_response :success, "#{way}: #{html}"
        assert_not_includes stored.text, "Earlier", way
        yield way, stored
      end
    end

    def save_in_app(html)
      patch page_body_path(@page), params: { page: { body: html, body_version: Page.find(@page.id).body_version } }, as: :json
      assert_response :success
    end

    def stored = Nokogiri::HTML5.fragment(Page.find(@page.id).body.body.to_html)
end

require "application_system_test_case"

# Pictures uploaded while datum had another address: they stay when copied or
# cut to another page, and a page holding one opens with it shown from here.
class AttachmentAddressesSystemTest < ApplicationSystemTestCase
  setup do
    @asked = Queue.new
    @earlier = TCPServer.new("127.0.0.1", 0)
    @listener = Thread.new { loop { @earlier.accept.then { @asked << it.gets; it.close } } }
    @page = pages(:handbook)
    @blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "roof.png", content_type: "image/png")
    @tag = %(<action-text-attachment sgid="#{@blob.attachable_sgid}" content-type="image/png" filename="roof.png" ) +
      %(url="http://127.0.0.1:#{@earlier.addr[1]}/rails/active_storage/blobs/redirect/x/roof.png"></action-text-attachment>)
    pages(:projects).update!(body: "<p>Roof plan</p>#{@tag}")
    @own = Rails.application.routes.url_helpers.rails_blob_path(@blob, only_path: true)
    sign_in_as members(:editor)
  end

  teardown do
    @listener.kill
    @earlier.close
  end

  test "a picture copied under an earlier address is kept on another page, and shown from here" do
    visit page_path(@page)
    paste "<p>From before</p>#{@tag}"
    assert_picture_shown
    assert_no_selector ".toast", wait: 0 # it goes by itself
    assert_selector ".save-status", text: /\ASaved\z/
    assert_includes Page.find(@page.id).body.body.to_html, %(url="#{@own}")
    assert_nothing_asked
  end

  test "a page stored under an earlier address opens with its picture, copied from there to another page by the keyboard" do
    visit page_path(pages(:projects), edit: "body")
    assert_picture_shown
    editor = rich_text_editor(".page-form")
    editor.send_keys [ SELECT_ALL, "a" ], [ SELECT_ALL, "c" ]

    visit page_path(@page)
    rich_text_editor(".page-form").click
    rich_text_editor(".page-form").send_keys [ SELECT_ALL, "v" ]
    assert_picture_shown
    assert_selector ".save-status", text: /\ASaved\z/
    assert_includes Page.find(@page.id).body.body.to_html, %(url="#{@own}")
    assert_nothing_asked
  end

  test "a picture pasted again on the page that holds it is shown from here" do
    visit page_path(pages(:projects), edit: "body")
    assert_picture_shown
    paste @tag
    assert_picture_shown count: 2
    assert_selector ".save-status", text: /\ASaved\z/
    assert_nothing_asked
  end

  test "reading a page that links to pictures and video elsewhere asks nothing there, and keeps its words" do
    away = "http://127.0.0.1:#{@earlier.addr[1]}/roof"
    @page.update!(body: "<p>x</p>")
    ActionText::RichText.where(record: @page).update_all(body: <<~HTML)
      <p>One</p><action-text-attachment content-type="image/png" url="#{away}.png"></action-text-attachment>
      <p>Two <img src="#{away}.png"></p><video src="#{away}.mp4" poster="#{away}.png" controls></video>
      <audio src="#{away}.mp3" controls></audio><embed src="#{away}.pdf"><p style="background-image: url(#{away}.png)">Three</p>
    HTML
    visit page_path(@page)
    assert_selector ".page-body", text: "A picture from another site is not shown here."
    [ "One", "Two", "Three" ].each { |words| assert_selector ".page-body p", text: words }
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    sleep 1 # a request would have come by now
    assert_nothing_asked
  end

  private
    def paste(html)
      editor = rich_text_editor(".page-form")
      editor.click
      page.execute_script(<<~JS, editor, html)
        const clipboardData = new DataTransfer()
        clipboardData.setData("text/html", arguments[1])
        arguments[0].dispatchEvent(new ClipboardEvent("paste", { clipboardData, bubbles: true, cancelable: true }))
      JS
    end

    def assert_picture_shown(count: 1)
      assert_selector ".page-form lexxy-editor figure img", count: count
      settled { shown == count }
      assert_equal count, shown, "a picture did not load"
    end

    def shown
      page.evaluate_script("[...document.querySelectorAll('.page-form lexxy-editor figure img')].filter(each => each.naturalWidth > 0).length")
    end

    def assert_nothing_asked = assert_empty(Array.new(@asked.size) { @asked.pop }, "the earlier address was asked for something")
end

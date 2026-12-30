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

  test "a file this workspace would not save is left out when pasted, and the words save" do
    gone = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "gone.png", content_type: "image/png")
    deleted = gone.attachable_sgid
    gone.destroy!
    theirs = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "theirs.png", content_type: "image/png")
    private_page = Page.create!(title: "Private", created_by: members(:owner), body: %(<action-text-attachment sgid="#{theirs.attachable_sgid}"></action-text-attachment>))
    Sharing.new(members(:owner), private_page).restrict
    unheld = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "unheld.png", content_type: "image/png")
    data, signature = @blob.attachable_sgid.split("--")

    visit page_path(@page)
    { "another datum's" => "#{data}--#{signature.reverse}", "deleted" => deleted, "on a page they cannot see" => theirs.attachable_sgid, "from another session" => unheld.attachable_sgid }.each do |why, sgid|
      [ "http://127.0.0.1:#{@earlier.addr[1]}/roof.png", "/rails/active_storage/blobs/redirect/x/roof.png" ].each_with_index do |address, index|
        words = "#{why} #{index}"
        paste %(<p>#{words}</p><action-text-attachment sgid="#{sgid}" content-type="image/png" filename="roof.png" url="#{address}"></action-text-attachment>)
        assert_selector ".toast", text: "was left out"
        assert_no_selector ".page-form lexxy-editor figure"
        rich_text_editor(".page-form").send_keys " and on"
        assert_selector ".save-status", text: /\ASaved\z/
        settled { Page.find(@page.id).body.to_plain_text.include?("and on") }
        stored = Page.find(@page.id).body
        assert_includes stored.to_plain_text, words
        assert_includes stored.to_plain_text, "and on"
        assert_not_includes stored.body.to_html, "action-text-attachment"
        find(".toast__close").click
        rich_text_editor(".page-form").send_keys [ SELECT_ALL, "a" ], :backspace
      end
    end
    assert_nothing_asked
  end

  test "Undo does not bring back a file that was left out" do
    data, signature = @blob.attachable_sgid.split("--")
    visit page_path(@page)
    paste %(<p>Words</p><action-text-attachment sgid="#{data}--#{signature.reverse}" content-type="image/png" filename="roof.png" url="/x/roof.png"></action-text-attachment>)
    editor = rich_text_editor(".page-form")
    editor.send_keys " typed straight on"
    assert_selector ".toast", text: "was left out"
    undo = find(".page-form lexxy-toolbar [name=undo]")
    redo_button = find(".page-form lexxy-toolbar [name=redo]")
    [ undo, redo_button, undo, undo, redo_button ].each do |button|
      button.click if button["aria-disabled"] != "true"
      assert_no_selector ".page-form lexxy-editor figure"
      assert_selector ".save-status", text: /\ASaved\z/
    end
    assert_not_includes Page.find(@page.id).body.body.to_html, "action-text-attachment"
  end

  test "a mention and a view from another workspace, or not for this page, are left out and the words save" do
    view = Page.add_table(created_by: members(:owner), title: "Pay").tap { Sharing.new(members(:owner), it).restrict }.views.first
    foreign = ->(thing) { thing.attachable_sgid.split("--").then { |data, signature| "#{data}--#{signature.reverse}" } }
    visit page_path(@page)
    { foreign.(members(:viewer)) => [ Mentions::CONTENT_TYPE, "A mention was left out" ], foreign.(view) => [ Embeds::CONTENT_TYPE, "An embedded view was left out" ],
      view.attachable_sgid => [ Embeds::CONTENT_TYPE, "An embedded view was left out" ] }.each_with_index do |(sgid, (type, words)), index|
      paste card(sgid, type, "Plan #{index}")
      assert_selector ".toast", text: words
      assert_no_selector ".page-form lexxy-editor action-text-attachment"
      settled { Page.find(@page.id).body.to_plain_text.include?("Plan #{index}") }
      assert_includes Page.find(@page.id).body.to_plain_text, "Plan #{index}"
      assert_selector ".save-status", text: /\ASaved\z/
      find(".toast__close").click
    end

    paste card(members(:viewer).attachable_sgid, Mentions::CONTENT_TYPE, "Ask")
    settled { Page.find(@page.id).body.body.attachables.include?(members(:viewer)) }
    assert_includes Page.find(@page.id).body.body.attachables, members(:viewer)
    assert_no_selector ".toast", wait: 0
  end

  test "what was left out is asked about again when pasted again, and kept once they were given access" do
    table = Page.add_table(created_by: members(:owner), title: "Pay").tap { Sharing.new(members(:owner), it).restrict }
    pasted = card(table.views.first.attachable_sgid, Embeds::CONTENT_TYPE, "Plan")
    visit page_path(@page)
    2.times do
      paste pasted
      assert_selector ".toast", text: "An embedded view was left out"
      assert_no_selector ".page-form lexxy-editor action-text-attachment"
      find(".toast__close").click
    end

    Sharing.new(members(:owner), table).add(members(:editor), "view")
    paste pasted
    settled { Page.find(@page.id).body&.body&.attachables.to_a.include?(table.views.first) }
    assert_includes Page.find(@page.id).body.body.attachables, table.views.first
    assert_no_selector ".toast", wait: 0
    find(".page-form lexxy-toolbar [name=undo]").click
    find(".page-form lexxy-toolbar [name=redo]").click
    assert_selector ".page-form lexxy-editor action-text-attachment"
  end

  test "a comment keeps its words when a file or a mention from elsewhere is pasted" do
    data, signature = members(:viewer).attachable_sgid.split("--")
    visit page_path(@page)
    paste card("#{data}--#{signature.reverse}", Mentions::CONTENT_TYPE, "Call them"), ".comment-form"
    assert_selector ".toast", text: "A mention was left out"
    paste @tag, ".comment-form" # the editor drops files in a comment by itself
    assert_no_selector ".comment-form lexxy-editor action-text-attachment, .comment-form lexxy-editor figure"
    click_on "Comment"
    assert_selector ".comment__body", text: "Call them"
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
    def card(sgid, type, words) = %(<p>#{words} <action-text-attachment sgid="#{sgid}" content-type="#{type}" content="&quot;&lt;span&gt;Card&lt;/span&gt;&quot;"></action-text-attachment></p>)

    def paste(html, form = ".page-form")
      editor = rich_text_editor(form)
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

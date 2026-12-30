require "application_system_test_case"

# #191: a picture pasted from a web page made every save of the page be
# refused, and leaving the page lost what had been typed. The picture is left
# out, the words are kept, and no page is left with unsaved text unasked.
class UnsavedTextTest < ApplicationSystemTestCase
  PICTURE = "https://pictures.example.invalid/roof.jpg"
  LEFT_OUT = "A picture or video from another site was left out. To add it, save it to your device, then upload it here."

  setup { @page = pages(:handbook) }

  test "text pasted with a web picture, and typed after it, is still there after leaving" do
    write_after_pasting %(<p>Roof plan</p><img src="#{PICTURE}" alt="Roof">)

    go_to_projects
    assert_no_selector "dialog.dialog--confirm"
    assert_equal "Roof plan\n\ntyped after", @page.reload.body.to_plain_text.gsub(/[[:space:]]*\n[[:space:]]*/, "\n\n")
    assert_no_match(/example\.invalid/, @page.body.to_s)
  end

  test "pictures inside tables and links, and videos, are left out and the words around them saved" do
    write_after_pasting <<~HTML
      <p>One <a href="https://example.invalid"><img src="#{PICTURE}"></a> two</p>
      <table><tr><td>Cell <img src="#{PICTURE}"></td></tr></table>
      <video src="https://pictures.example.invalid/roof.mp4"></video><p>Three</p>
    HTML

    assert_selector ".toast", text: LEFT_OUT
    assert_no_selector ".page-form lexxy-editor img"
    assert_selector ".save-status", text: /\ASaved\z/
    text = @page.reload.body.to_plain_text
    [ "One", "two", "Cell", "Three", "typed after" ].each { assert_includes text, it }
    assert_no_match(/example\.invalid\/roof/, @page.body.to_s)
  end

  test "a pasted picture that brings its own file is uploaded and kept, with nothing said" do
    image = Base64.strict_encode64(Rails.root.join("public/icon.png").binread)
    write_after_pasting %(<p>Roof plan</p><img src="data:image/png;base64,#{image}">)

    assert_selector ".page-form lexxy-editor img", wait: 15
    assert_selector ".save-status", text: /\ASaved\z/, wait: 15
    assert_no_selector ".toast"
    assert_equal 1, @page.reload.body.embeds.count
  end

  # Whatever the reason a save is refused: here, something copied from another app's editor.
  test "leaving a page by a link or by Back asks when its text would not save, and Cancel keeps it" do
    open_after_projects
    paste_and_type REFUSED

    answer_confirm("This page holds something datum cannot keep here", with: "Cancel") { go_to_projects(arrive: false) }
    assert_current_path page_path(@page)
    assert_selector ".page-form lexxy-editor", text: "typed after"

    answer_confirm("Leave without saving?", with: "Cancel") { page.go_back }
    assert_current_path page_path(@page)
    assert_selector ".page-form lexxy-editor", text: "typed after"
    assert page.evaluate_script("!window.dispatchEvent(new Event('beforeunload', { cancelable: true }))"), "closing the tab did not ask"

    answer_confirm("Leave without saving?", with: "Leave") { page.go_back }
    assert_field "Title", with: "Projects"
    assert_current_path page_path(pages(:projects))
    page.go_forward
    assert_current_path page_path(@page)
  end

  test "leaving a page at once by Back saves what was just typed, without asking" do
    open_after_projects
    rich_text_editor(".page-form").click
    rich_text_editor(".page-form").send_keys "Bring the keys"
    page.go_back
    assert_current_path page_path(pages(:projects))
    assert_no_selector "dialog.dialog--confirm"
    assert_equal "Bring the keys", @page.reload.body.to_plain_text
  end

  test "closing a row's side panel asks when its notes would not save" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    find("[role=row]", text: "Roof").hover
    click_on "Open Roof"
    paste_and_type REFUSED, form: ".row-panel .page-form"

    answer_confirm("Close without saving?", with: "Cancel") { click_on "Close" }
    assert_selector ".row-panel lexxy-editor", text: "typed after"
    answer_confirm("Close without saving?", with: "Close without saving") { click_on "Close" }
    assert_no_selector ".row-panel"
  end

  REFUSED = %(<p>From elsewhere</p><action-text-attachment sgid="abc--def" content-type="image/png" url="#{PICTURE}" filename="roof.png"></action-text-attachment>)

  private
    def write_after_pasting(html)
      sign_in_as members(:editor)
      visit page_path(@page)
      paste_and_type html
    end

    # The projects page, then this one by its link, so Back is Turbo's.
    def open_after_projects
      sign_in_as members(:editor)
      visit page_path(pages(:projects))
      assert_field "Title", with: "Projects"
      within("#sidebar") { click_on "Handbook" }
      assert_current_path page_path(@page)
    end

    def go_to_projects(arrive: true)
      within("#sidebar") { click_on "Projects" }
      assert_current_path page_path(pages(:projects)) if arrive
    end

    def paste_and_type(html, form: ".page-form")
      editor = rich_text_editor(form)
      editor.click
      page.execute_script(<<~JS, editor, html)
        const clipboardData = new DataTransfer()
        clipboardData.setData("text/html", arguments[1])
        clipboardData.setData("text/plain", "Roof plan")
        arguments[0].dispatchEvent(new ClipboardEvent("paste", { clipboardData, bubbles: true, cancelable: true }))
      JS
      editor.send_keys "typed after"
      assert_selector "#{form} lexxy-editor", text: "typed after"
    end
end

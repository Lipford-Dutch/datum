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
    assert_no_selector ".toast", wait: 0 # it goes by itself
    assert_equal 1, @page.reload.body.embeds.count
  end

  # Whatever the reason a save is refused: here, something copied from another app's editor,
  # when the question whether it may stay (outside_files.js) gets no answer.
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
    assert_field "Title", with: "Projects"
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

  # Answered with the mouse, the question takes the cursor out of the field.
  test "after Cancel by mouse a page's title is typed on where the cursor was" do
    open_after_projects
    refuse_saves
    find_field("Title").click
    page.driver.browser.action.send_keys(:end, " and more", :left, :left).perform
    answer_confirm("Leave without saving?", with: "Cancel") { page.go_back }
    page.driver.browser.action.send_keys("X").perform
    assert_field "Title", with: "Handbook and moXre"
    page.execute_script("document.activeElement.setSelectionRange(0, 8, 'backward')")
    answer_confirm("Leave without saving?", with: "Cancel") { page.go_back }
    assert_equal [ 0, 8, "backward" ], page.evaluate_script("(f => [ f.selectionStart, f.selectionEnd, f.selectionDirection ])(document.activeElement)")
    page.driver.browser.action.send_keys("Guide").perform
    assert_field "Title", with: "Guide and moXre"
  end

  test "after Cancel by mouse a row's field is typed on where the cursor was" do
    jobs = create_jobs_table
    notes, mail, day = add_field(jobs.table, "Remarks", "long_text"), add_field(jobs.table, "Mail", "email"), add_field(jobs.table, "Day", "date")
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    find("[role=row]", text: "Roof").hover
    click_on "Open Roof"
    assert_selector ".row-panel form#row_values"
    refuse_saves
    step = -> { page.driver.browser.action.key_down(:alt).send_keys(:down).key_up(:alt).perform }
    { jobs.price => [ "12", "172" ], notes => [ "Two words", "Two word7s" ], mail => [ "ab@example.test", "ab@example.tes7t" ] }.each do |field, (text, typed)|
      input = find(".row-panel [name='values[#{field.key}]']")
      input.set(text)
      page.driver.browser.action.send_keys(:end, :left).perform
      answer_confirm("Close without saving?", with: "Cancel", &step)
      page.driver.browser.action.send_keys("7").perform
      assert_equal typed, input.value, field.name
    end
    input = find(".row-panel [name='values[#{day.key}]']")
    input.click
    page.driver.browser.action.send_keys("11102026").perform
    assert_equal "2026-11-10", input.value
    answer_confirm("Close without saving?", with: "Cancel", &step)
    page.driver.browser.action.send_keys("2025").perform # the year had the cursor
    assert_equal "2025-11-10", input.value
  end

  test "a save that never answers is not waited for without an end" do
    open_after_projects
    hold_saves
    rich_text_editor(".page-form").click
    rich_text_editor(".page-form").send_keys "Bring the keys"

    answer_confirm("Still saving: datum has not answered yet.", with: "Cancel") { go_to_projects(arrive: false) }
    assert_current_path page_path(@page)
    answer_confirm("Still saving: datum has not answered yet.", with: "Cancel") { page.go_back }
    assert_current_path page_path(@page)
    click_on "Done editing the page"
    assert_selector ".save-status", text: "Still saving. Choose Done again in a moment."
    answer_confirm("Still saving: datum has not answered yet.", with: "Leave") { go_to_projects(arrive: false) }
    assert_current_path page_path(pages(:projects))
  end

  test "text typed while a slow save is on its way is saved too, and the question then answers itself" do
    open_after_projects
    hold_saves
    editor = rich_text_editor(".page-form")
    editor.click
    editor.send_keys "Bring the keys"
    assert_selector ".save-status", text: "Saving…"
    editor.send_keys " and the plans"
    go_to_projects(arrive: false)
    assert_selector "dialog.dialog--confirm[open]", text: "Still saving: datum has not answered yet."
    page.execute_script("window.releaseSaves()")

    assert_current_path page_path(pages(:projects))
    assert_no_selector "dialog.dialog--confirm"
    assert_equal "Bring the keys and the plans", @page.reload.body.to_plain_text
  end

  test "a page moved to the trash with text just typed saves it first, and offers Undo" do
    open_after_projects
    rich_text_editor(".page-form").click
    rich_text_editor(".page-form").send_keys "Bring the keys"
    move_to_trash

    assert_message "is in the trash"
    assert_button "Undo"
    assert_no_selector "dialog.dialog--confirm"
    assert_predicate @page.reload, :trashed?
    assert_equal "Bring the keys", @page.body.to_plain_text
  end

  test "text that would not save is asked about before a page is trashed or added, not after" do
    open_after_projects
    paste_and_type REFUSED

    answer_confirm("Leave without saving?", with: "Cancel") { move_to_trash }
    assert_not_predicate @page.reload, :trashed?
    assert_no_difference -> { Page.count } do
      answer_confirm("Leave without saving?", with: "Cancel") { within("#sidebar") { click_on "Add a page", exact: true } }
    end
    assert_selector ".page-form lexxy-editor", text: "typed after"

    answer_confirm("Leave without saving?", with: "Leave") { move_to_trash }
    assert_message "is in the trash" # the editor has an Undo button too
    assert_button "Undo"
    assert_predicate @page.reload, :trashed?
  end

  # Both clicks in one go: as close together as two can be.
  test "another way out taken right after Cancel is asked about too, and is the one taken" do
    open_after_projects
    paste_and_type REFUSED
    ways = { "a button" => "document.querySelector('#sidebar form[action=\"/pages\"] button')", "a link" => "document.querySelector('#sidebar a[href=\"#{page_path(pages(:projects))}\"]')" }
    ways.each do |way, element|
      find("#sidebar a", text: "Projects").click
      assert_selector "dialog.dialog--confirm[open]", text: "Leave without saving?"
      assert page.evaluate_script("Boolean(#{element})"), "#{way} is not there"
      answer_confirm("Leave without saving?", with: "Cancel") do
        page.execute_script("document.querySelector('dialog.dialog--confirm .button[value=\"\"]').click(); #{element}.click()")
        assert_selector "dialog.dialog--confirm[open]", text: "Leave without saving?", count: 1
      end
      assert_selector ".page-form lexxy-editor", text: "typed after"
    end

    find("#sidebar a", text: "Projects").click
    assert_selector "dialog.dialog--confirm[open]", text: "Leave without saving?"
    assert_difference -> { Page.count } do
      answer_confirm("Leave without saving?", with: "Leave") do
        page.execute_script("document.querySelector('dialog.dialog--confirm .button[value=\"\"]').click(); #{ways["a button"]}.click()")
      end
      assert_no_selector ".page-form lexxy-editor", text: "typed after"
    end
  end

  test "a comment is posted without a question while the page's text would not save" do
    open_after_projects
    paste_and_type REFUSED
    rich_text_editor(".comment-form").click
    rich_text_editor(".comment-form").send_keys "Looks good"
    click_on "Comment"
    assert_selector ".comment__body", text: "Looks good"
    assert_no_selector "dialog.dialog--confirm"
    assert_selector ".page-form lexxy-editor", text: "typed after"
  end

  test "Back pressed twice asks once" do
    open_after_projects
    paste_and_type REFUSED
    page.execute_script("history.back(); setTimeout(() => history.back(), 300)")
    assert_selector "dialog.dialog--confirm[open]"
    page.execute_script("history.back()")
    sleep 0.5 # a second question would have come by now
    assert_selector "dialog.dialog--confirm", count: 1
    within("dialog.dialog--confirm") { click_on "Cancel" }
    assert_no_selector "dialog.dialog--confirm"
    assert_current_path page_path(@page)
    assert_selector ".page-form lexxy-editor", text: "typed after"
  end

  test "two steps back in one go still come back to the page and ask" do
    open_after_projects
    visit page_path(pages(:projects))
    [ "Handbook", "Projects", "Handbook" ].each do |name|
      within("#sidebar") { click_on name }
      assert_field "Title", with: name
    end
    paste_and_type REFUSED
    [ "history.back(); history.back()", "history.go(-2)", "history.back(); setTimeout(() => history.back(), 5)" ].each do |back|
      answer_confirm("Leave without saving?", with: "Cancel") { page.execute_script(back) }
      assert_current_path page_path(@page)
      assert_selector ".page-form lexxy-editor", text: "typed after"
    end
    answer_confirm("Leave without saving?", with: "Leave") { page.execute_script("history.back()") }
    assert_current_path page_path(pages(:projects))
    assert_field "Title", with: "Projects"
  end

  # The second step leaves for a page loaded whole, which the browser asks
  # about in its own words (the driver answers yes). Whichever question comes
  # first, the address and what is shown stay the same page.
  test "two steps back in one go past a page loaded whole never show one page at another's address" do
    open_after_projects
    paste_and_type REFUSED
    page.execute_script("history.back(); history.back()")
    asked = -> { has_selector?("dialog.dialog--confirm[open]", wait: 0) && page.current_path == page_path(@page) }
    left = -> { has_no_selector?(".page-form lexxy-editor", text: "typed after", wait: 0) }
    settled { asked.call || left.call }
    assert asked.call || left.call, "the text is shown at #{page.current_path}, with no question"
  end

  test "a table's field controls, and copying the rest of a duplicate, ask before anything is sent" do
    jobs = create_jobs_table
    BulkTask.create!(table: jobs.table, member: members(:editor), kind: "duplicate", state: "stopped", total: 5, done: 1, options: { "rows" => 5 }, message: "Stopped.")
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    paste_and_type REFUSED

    answer_confirm("Leave without saving?", with: "Cancel") { click_on "Copy the rest" }
    assert_equal "stopped", BulkTask.last.state
    find("#fields > summary").send_keys(:enter)
    a_moment_later
    find("summary[aria-label='Change Price']").send_keys(:enter)
    assert_button "Move Price down"
    a_moment_later
    answer_confirm("Leave without saving?", with: "Cancel") { find_button("Move Price down").send_keys(:enter) }
    assert_equal jobs.table.fields.order(:position).map(&:id), jobs.table.fields.reload.order(:position).map(&:id)
    assert_selector ".page-form lexxy-editor", text: "typed after"
  end

  test "nothing pasted asks another site for anything, in a page or a comment" do
    outside = OutsideSite.new
    picture = outside.url("/roof.png")
    escaped = ERB::Util.html_escape(%(<b>Roof</b><img src="#{picture}">))
    styled = ERB::Util.html_escape(%(<b style="background-image: url(#{picture})">Roof</b>))
    sign_in_as members(:editor)
    visit page_path(@page)

    [ %(<img src="#{picture}">),
      %(<action-text-attachment sgid="abc--def" content-type="image/png" url="#{picture}"></action-text-attachment>),
      %(<action-text-attachment sgid="abc--def" content-type="#{Mentions::CONTENT_TYPE}" content="#{escaped}"></action-text-attachment>),
      %(<action-text-attachment sgid="abc--def" content-type="#{Mentions::CONTENT_TYPE}" content="#{styled}"></action-text-attachment>),
      %(<action-text-attachment content="#{escaped}"></action-text-attachment>) ].each do |attachment|
      [ ".page-form", ".comment-form" ].each { |form| paste_and_type("<p>From elsewhere</p>#{attachment}", form: form) }
    end

    assert_empty outside.asked, "another site was asked for a picture"
    assert_selector ".save-status", text: /\ASaved\z/
    assert_includes @page.reload.body.to_plain_text, "typed after"
  ensure
    outside&.close
  end

  test "opening a page that holds a web picture from before says nothing and changes nothing" do
    @page.body = "<p>Roof plan</p>"
    @page.save!
    @page.body.update_column(:body, %(<p>Roof plan</p><action-text-attachment url="#{PICTURE}" content-type="image/*"></action-text-attachment>))
    sign_in_as members(:editor)
    visit page_path(@page, edit: "body")
    assert_selector ".page-form lexxy-editor", text: "Roof plan"
    sleep 1 # the message or a save would have come by now
    assert_no_selector ".toast", wait: 0 # it goes by itself
    assert_no_selector ".save-status", text: "Saved"
    rich_text_editor(".page-form").send_keys "typed after"
    assert_selector ".save-status", text: /\ASaved\z/
    assert_includes @page.reload.body.to_plain_text, "typed after"
  end

  REFUSED = %(<p>From elsewhere</p><action-text-attachment sgid="abc--def" content-type="application/vnd.other.thing" content="A card"></action-text-attachment>)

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

    def move_to_trash
      find("summary[aria-label='Page actions']").click unless has_button?("Move to trash", wait: 0)
      click_on "Move to trash"
    end

    # Saves of the body wait, as with a server that does not answer, until released.
    def hold_saves
      page.execute_script(<<~JS)
        const send = window.fetch
        const held = new Promise(resolve => { window.releaseSaves = resolve })
        window.fetch = (address, options) => String(address).endsWith("/body") ? held.then(() => send(address, options)) : send(address, options)
      JS
    end

    def refuse_saves
      page.execute_script(<<~JS)
        const send = window.fetch
        window.fetch = (address, options) => (options?.method || "GET").toUpperCase() === "GET" ? send(address, options) : Promise.reject(new TypeError("offline"))
      JS
    end

    def leave_question_unanswered
      page.execute_script(<<~JS)
        const send = window.fetch
        window.fetch = (address, options) => String(address).includes("/attachable?") ? Promise.reject(new TypeError("offline")) : send(address, options)
      JS
    end

    def paste_and_type(html, form: ".page-form")
      leave_question_unanswered if html == REFUSED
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

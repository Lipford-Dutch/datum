require "application_system_test_case"

# A comment open for editing while the activity list around it is loaded again
# (comment_edits.js).
class CommentEditsTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @roof = @jobs.roof
    @first = comment!(members(:editor), @roof, "<p>First words</p>")
    sign_in_as members(:editor)
  end

  test "an activity reload keeps focus on Edit after Save and leaves it alone once it moves" do
    start_editing @first
    within("##{comment_id(@first)}") { click_on "Save" }
    edit = "##{comment_id(@first)} a:focus"
    assert_selector edit, text: "Edit"
    comment!(members(:owner), @roof, "<p>After Save</p>")
    assert_selector "#activity .comment__body", text: "After Save"
    assert_selector edit, text: "Edit"

    price = "[data-key='#{@jobs.price.key}'] input"
    find(price).click
    comment!(members(:owner), @roof, "<p>After moving on</p>")
    assert_selector "#activity .comment__body", text: "After moving on"
    assert_selector "#{price}:focus"
  end

  test "it stays, with its cursor and undo, when another member comments" do
    start_editing @first
    comment!(members(:owner), @roof, "<p>From another</p>")
    assert_selector "#activity .comment__body", text: "From another"
    assert_draft @first
    assert_equal comment_id(@first), page.evaluate_script("document.activeElement.closest('turbo-frame').id")
    page.driver.browser.action.send_keys("er").perform
    assert_draft @first, "First words and a drafter"
    # How much one undo takes back goes by how fast it was typed, so once for each letter at most.
    " and a drafter".size.times { page.driver.browser.action.key_down(SELECT_ALL).send_keys("z").key_up(SELECT_ALL).perform }
    assert_selector "##{comment_id(@first)} lexxy-editor .lexxy-editor__content", text: "First words", exact_text: true
    page.driver.browser.action.send_keys(" and a draft").perform
    within("##{comment_id(@first)}") { click_on "Save" }
    assert_selector "##{comment_id(@first)} .comment__body", text: "First words and a draft"
    assert_selector "#activity .comment", count: 2
  end

  test "it stays when another member changes the row, and the change is listed once" do
    start_editing @first
    Rows::Write.new(members(:owner)).update(@roof, { @jobs.price.key => 5 })
    assert_selector "#activity .activity__entry", text: "changed Price", count: 1
    assert_draft @first
    order = all("#activity .activity__entry").map { it.text }
    find("##{comment_id(@first)}").click_on "Cancel"
    assert_no_selector "#activity form.comment-form lexxy-editor", text: "a draft"
    visit current_path
    assert_selector "#activity .activity__entry", count: order.size
    assert_equal order.index { it.include?("changed Price") }, all("#activity .activity__entry").map { it.text }.index { it.include?("changed Price") }
  end

  test "it stays when the member changes a field of the row, and when they post another comment" do
    start_editing @first
    find("[data-key='#{@jobs.price.key}'] input").set("77")
    page.driver.browser.action.send_keys(:tab).perform
    assert_selector "#activity .activity__entry", text: "to $77.00"
    assert_draft @first
    box = find("#activity > .comment-form lexxy-editor [contenteditable][data-lexical-editor]")
    box.click
    box.send_keys("Another of mine")
    click_on "Comment"
    assert_selector "#activity .comment__body", text: "Another of mine"
    assert_draft @first
  end

  test "two open at once both stay, and Cancel on one leaves the other" do
    second = comment!(members(:editor), @roof, "<p>Second words</p>")
    start_editing @first
    start_editing second
    comment!(members(:owner), @roof, "<p>From another</p>")
    assert_selector "#activity .comment__body", text: "From another"
    assert_draft @first
    assert_draft second
    within("##{comment_id(@first)}") { click_on "Cancel" }
    assert_selector "##{comment_id(@first)} .comment__body", text: "First words", exact_text: true
    assert_draft second
  end

  test "it stays when the list is asked for its comments only, and for everything again" do
    start_editing @first
    click_on "Comments only"
    assert_selector "#activity a[aria-current]", text: "Comments only"
    assert_draft @first
    click_on "All activity"
    assert_selector "#activity a[aria-current]", text: "All activity"
    assert_draft @first
  end

  test "one further down than the list goes stays, and the list is brought up to date after it" do
    @first.update_columns(created_at: 2.days.ago)
    Activity::PER_BATCH.times { |n| comment!(members(:owner), @roof, "<p>Number #{n}</p>") }
    open_page
    click_on "Show earlier activity"
    start_editing @first, open: false
    comment!(members(:owner), @roof, "<p>From another</p>")
    asked_again
    assert_draft @first
    assert_no_text "From another"
    within("##{comment_id(@first)}") { click_on "Save" }
    assert_selector "#activity .comment__body", text: "From another"
    assert_equal "First words and a draft", @first.reload.body.to_plain_text
  end

  test "it stays when an owner deletes it, and saving says so" do
    start_editing @first
    Comments::Write.new(members(:owner)).delete(@first)
    comment!(members(:owner), @roof, "<p>From another</p>")
    assert_selector "#activity .comment__body", text: "From another"
    assert_draft @first
    within("##{comment_id(@first)}") { click_on "Save" }
    assert_selector "##{comment_id(@first)} [role=alert]", text: "This comment was deleted, so your changes are not saved. Copy what you want to keep."
    assert_draft @first
    within("##{comment_id(@first)}") { click_on "Cancel" }
    assert_selector "##{comment_id(@first)} .comment__deleted"
  end

  private
    def comment_id(comment) = "comment_#{comment.id}"

    def open_page
      visit page_path(@roof)
      assert_selector "[data-live=connected]" if page.has_selector?("[data-live]", wait: 0)
      assert_selector "#activity turbo-cable-stream-source[connected]", visible: :all
      page.execute_script("addEventListener('turbo:frame-load', e => { if (e.target.id.startsWith('activity_list')) window.loads = (window.loads || 0) + 1 })")
    end

    def start_editing(comment, open: true)
      open_page if open && page.current_path != page_path(@roof)
      within("##{comment_id(comment)}") { click_on "Edit" }
      editor = find("##{comment_id(comment)} lexxy-editor [contenteditable][data-lexical-editor]")
      editor.click
      editor.send_keys(:end, " and a draft")
      assert_draft comment
    end

    def assert_draft(comment, text = "and a draft") = assert_selector("##{comment_id(comment)} lexxy-editor", text: text)

    def asked_again
      settled { page.evaluate_script("window.loads > 0") }
      assert page.evaluate_script("window.loads > 0"), "the list was not loaded again"
    end
end

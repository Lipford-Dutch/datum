require "application_system_test_case"

# Comments, mentions and the bell in a real browser, across two sessions.
class ActivityTest < ApplicationSystemTestCase
  test "a mention typed with @ notifies the owner: their bell and the panel change without a reload" do
    handbook = pages(:handbook)
    sign_in_as members(:owner)
    visit page_path(handbook)
    assert_selector "#notification_bell .icon-button"
    assert_no_selector ".bell__count"

    using_session(:editor) do
      sign_in_as members(:editor)
      visit page_path(handbook)
      assert_selector ".comment-form lexxy-prompt[connected]", visible: :all
      editor = find(".comment-form lexxy-editor [contenteditable]")
      editor.click
      # Lexxy loads the initial menu and the filtered results separately.
      editor.send_keys("Over to @")
      option = ".comment-form .lexxy-prompt-menu--visible [role=option][aria-selected]"
      assert_selector option, text: "Eddie Editor"
      editor.send_keys("Oli")
      assert_selector "#{option}:only-child", text: "Olive Owner"
      editor.send_keys(:enter, " for the plans")
      assert_selector ".comment-form .mention", text: "@Olive Owner"
      click_on "Comment"
      assert_selector "#activity .comment__body", text: /Over to\s*@Olive Owner\s*for the plans/
    end

    assert_selector "#notification_bell .bell__count", text: "1"
    assert_selector "#activity .comment__body", text: /Over to\s*@Olive Owner\s*for the plans/
    find("#notification_bell a").click
    click_on "Eddie Editor mentioned you on Handbook"
    assert_current_path page_path(handbook)
    assert_no_selector ".bell__count"
  end

  test "at 360px the panel and the bell work without sideways scroll" do
    jobs = create_jobs_table
    comment!(members(:editor), jobs.roof, "<p>A long word: #{"x" * 80} and #{mention(members(:owner))}</p>")
    sign_in_as members(:owner)
    viewport(360, 740)
    visit page_path(jobs.roof)

    assert_selector "#activity .comment__body", text: "@Olive Owner"
    assert_selector "#notification_bell .bell__count", text: "1"
    assert_no_sideways_scroll
    click_on "Comments only"
    assert_selector "#activity a[aria-current]", text: "Comments only"
    assert_no_sideways_scroll
    find("#notification_bell a").click
    assert_selector ".notification__link", text: "Eddie Editor mentioned you on Roof in Jobs"
    assert_no_sideways_scroll
  ensure
    viewport(1280, 800)
  end
end

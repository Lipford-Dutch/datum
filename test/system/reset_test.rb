require "application_system_test_case"

# What is done to the browser once a test is over (application_system_test_case.rb).
class ResetSystemTest < ApplicationSystemTestCase
  test "a page with unsaved text asks before it is left, until its test is over" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook), edit: "body")
    editor = rich_text_editor(".page-form")
    editor.click
    editor.send_keys "not saved yet"
    assert asks_before_leaving?, "while the test runs"

    page.driver.stop_asking
    assert_not asks_before_leaving?, "once it is over"
  end

  test "so does one in a second window" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    second = page.open_new_window
    page.switch_to_window(second)
    visit page_path(pages(:handbook), edit: "body")
    editor = rich_text_editor(".page-form")
    editor.click
    editor.send_keys "not saved yet"
    assert asks_before_leaving?, "while the test runs"

    page.driver.stop_asking
    page.switch_to_window(second)
    assert_not asks_before_leaving?, "once it is over"
  end

  private
    # As Chrome finds out, but nothing leaves and no save is sent.
    def asks_before_leaving?
      page.evaluate_script(<<~JS)
        (() => {
          const event = document.createEvent("BeforeUnloadEvent"), send = window.fetch
          event.initEvent("beforeunload", false, true)
          window.fetch = () => new Promise(() => {})
          window.dispatchEvent(event)
          window.fetch = send
          return event.defaultPrevented || event.returnValue !== ""
        })()
      JS
    end
end

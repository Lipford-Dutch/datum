require "application_system_test_case"

class LatestSaveTest < ApplicationSystemTestCase
  setup do
    sign_in_as members(:editor)
    visit page_path(pages(:projects))
    assert_field "Title", with: "Projects"
    within("#sidebar") { click_on "Handbook" }
    assert_field "Title", with: "Handbook"
    @editor = rich_text_editor(".page-form")
    @editor.click
    page.execute_script(<<~JS)
      const send = window.fetch
      window.bodies = []
      const held = new Promise(resolve => window.release = resolve)
      window.fetch = async (url, options) => {
        if (!String(url).endsWith("/body")) return send(url, options)
        bodies.push(options.body.get("page[body]"))
        const response = await send(url, options)
        if (bodies.length === 1) {
          document.body.dataset.answered = "yes"
          await held
        }
        return response
      }
    JS
    @editor.send_keys "Bring the keys"
    assert_selector "body[data-answered=yes]"
  end

  test "the status waits for the latest text" do
    type_more
    assert_selector "#save-status", exact_text: "Not saved yet", wait: 0
    page.execute_script("document.querySelector('.body-editor').requestSubmit()")
    assert_selector "#save-status", exact_text: "Saved"
    assert_includes page.evaluate_script("bodies[1]"), "Bring the keys and the plans"
    page.refresh
    assert_selector ".page-body", text: "Bring the keys and the plans"
  end

  test "the status waits for the title too" do
    page.execute_script("document.querySelector('.page-head__title').dataset.autosaveDelayValue = '60000'")
    fill_in "Title", with: "New handbook"
    release_body
    assert_selector "#save-status", exact_text: "Not saved yet", wait: 0
    page.execute_script("document.querySelector('.page-head__title').requestSubmit()")
    assert_selector "#save-status", exact_text: "Saved"
    assert_equal "New handbook", pages(:handbook).reload.title
  end

  test "saving the title brings back the reason the body was not saved" do
    type_more
    page.execute_script(<<~JS)
      const send = window.fetch
      window.fetch = (url, options) => String(url).endsWith("/body") ? Promise.reject(new TypeError("offline")) : send(url, options)
      document.querySelector(".body-editor").requestSubmit()
      document.querySelector(".page-head__title").dataset.autosaveDelayValue = "60000"
    JS
    problem = "Not saved. Check the connection and try again."
    assert_selector "#save-status", exact_text: problem

    fill_in "Title", with: "New handbook"
    assert_selector "#save-status", exact_text: "Not saved yet"
    page.execute_script("document.querySelector('.page-head__title').requestSubmit()")
    assert_selector "#save-status", exact_text: problem
    assert_equal "New handbook", pages(:handbook).reload.title
  end

  private
    # Keep the next timer out of the way until the first answer has been read.
    def type_more
      page.execute_script("document.querySelector('.body-editor').dataset.autosaveDelayValue = '60000'")
      @editor.send_keys " and the plans"
      assert_selector "#save-status", exact_text: "Not saved yet"
      release_body
    end

    def release_body
      version = find("[data-autosave-target=version]", visible: :all).value
      page.execute_script("window.release()")
      assert_selector "[data-autosave-target=version]", visible: :all do |field|
        field.value != version
      end
    end
end

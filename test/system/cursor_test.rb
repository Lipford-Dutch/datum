require "application_system_test_case"

# A browser moves the cursor at once and tells the editor a moment later. On a
# busy page the next key can come in between (cursor.js).
class CursorSystemTest < ApplicationSystemTestCase
  setup do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook), edit: "body")
    @editor = rich_text_editor(".page-form")
    @editor.click
    assert_lines ""
  end

  test "Enter goes where the cursor was just moved, and leaves the word that was selected" do
    select_word
    keys_before_the_editor_hears "ArrowRight", 4, "Enter"
    assert_lines "word", " next"
  end

  test "Backspace goes where the cursor was just moved, and leaves the word that was selected" do
    select_word
    keys_before_the_editor_hears "ArrowRight", 4, "Backspace"
    assert_lines "wor next"
  end

  test "a click counts as moving the cursor too" do
    select_word
    keys_before_the_editor_hears "click", 4, "Backspace"
    assert_lines "wor next"
  end

  test "a selection just made longer with Shift goes whole" do
    select_word
    keys_before_the_editor_hears "ArrowRight", 6, "Backspace", from: 0
    assert_lines "ext"
  end

  test "dragging back to select less leaves what is no longer selected" do
    @editor.send_keys("word next")
    drag_to 9
    assert_editor_selection "word next"
    keys_before_the_editor_hears nil, 4, "Backspace", from: 0
    assert_lines " next"
  end

  test "a key pressed during a drag, such as Shift, does not end it" do
    @editor.send_keys("word next")
    drag_to 9
    assert_editor_selection "word next"
    @editor.send_keys(:shift)
    keys_before_the_editor_hears nil, 4, "Backspace", from: 0
    assert_lines " next"
  end

  test "a drag is watched no longer once the focus leaves the editor or the mouse is let go" do
    body, comment = @editor, rich_text_editor(".comment-form")
    @editor.send_keys("word next")
    comment.click
    comment.send_keys("a comment")
    body.click
    assert_editor_selection ""

    drag_to 9
    assert_editor_selection "word next"
    page.execute_script("arguments[0].focus()", comment)
    assert_equal 0, times_told { keys_before_the_editor_hears nil, 4, "Shift", from: 0 }, "the focus has left"
    assert_equal 0, times_told { keys_before_the_editor_hears nil, 4, "Shift", from: 0, at: comment }, "the other editor was not dragged in"

    body.click
    drag_to 9
    assert_equal 0, times_told { keys_before_the_editor_hears nil, 4, "Shift", from: 0, selected_in: find("h2", text: "Activity") }, "what is selected is outside the editor"

    body.click
    drag_to 9
    page.execute_script("arguments[0].dispatchEvent(new MouseEvent('mouseup', { bubbles: true }))", body)
    drag_to 4, press: false
    assert_editor_selection "word"
    assert_equal 0, times_told { keys_before_the_editor_hears nil, 6, "Shift", from: 0 }, "the mouse was let go"
  end

  test "the comment editor knows too" do
    @editor = rich_text_editor(".comment-form")
    @editor.click
    select_word
    keys_before_the_editor_hears "ArrowRight", 4, "Backspace"
    assert_lines "wor next"
  end

  { "bold" => "strong", "unordered-list" => "li" }.each do |button, tag|
    test "a toolbar button goes where the cursor was just moved: #{button}" do
      select_word
      keys_before_the_editor_hears "ArrowRight", 4, find(".page-form [name=#{button}]")
      page.driver.browser.action.send_keys("X").perform
      wait_until { @editor.text == "wordX next" }
      assert_equal "wordX next", @editor.text
      assert_equal button == "bold" ? "X" : "wordX next", @editor.find(tag).text
    end
  end

  test "the editor is told once, only when the cursor has moved, and nothing else changes" do
    select_word
    assert_equal 0, times_told { keys_before_the_editor_hears "ArrowLeft", 0, "Shift", from: 4 }, "the cursor stayed"
    assert_equal 0, times_told { keys_before_the_editor_hears "Shift", 2, "Shift" }, "no key or click moved it"
    assert_equal 0, times_told { keys_before_the_editor_hears "ArrowRight", 3, "Shift", composing: true }, "an input method is writing"

    assert_equal 1, times_told { keys_before_the_editor_hears "ArrowRight", 4, "Shift" }
    assert_equal [ 4, 4 ], page.evaluate_script("[ getSelection().anchorOffset, getSelection().focusOffset ]")
    assert_editor_selection ""
    assert_lines "word next"
  end

  private
    def select_word
      @editor.send_keys("word next", *[ :left ] * " next".size, *[ [ :shift, :left ] ] * "word".size)
      assert_editor_selection "word"
    end

    # The first key or click moves the browser's cursor to offset (or selects
    # from from to it), and the second, or the click of a button given instead,
    # comes before the browser has told the editor: all in one task.
    def keys_before_the_editor_hears(move, offset, key, from: offset, composing: false, at: @editor, selected_in: at)
      page.execute_script(<<~JS, at, move, offset, key, from, composing, selected_in)
        const [ root, move, offset, key, from, isComposing, selectedIn ] = arguments
        const press = name => root.dispatchEvent(new KeyboardEvent("keydown", { key: name, code: name, isComposing, bubbles: true, cancelable: true }))
        if (move === "click") root.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, cancelable: true }))
        else if (move) press(move)
        const text = document.createTreeWalker(selectedIn, NodeFilter.SHOW_TEXT).nextNode()
        getSelection().setBaseAndExtent(text, from, text, offset)
        if (typeof key === "string") return press(key)
        for (const name of [ "mousedown", "mouseup", "click" ]) key.dispatchEvent(new MouseEvent(name, { bubbles: true, cancelable: true }))
      JS
    end

    # Presses the mouse at the start and drags to offset; returns once the
    # browser has told the editor of it. It tells of nothing, and this fails,
    # when that is what was selected already.
    def drag_to(offset, press: true)
      page.evaluate_async_script(<<~JS, @editor, offset, press)
        const [ root, offset, press, done ] = arguments
        if (press) root.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, cancelable: true }))
        const text = document.createTreeWalker(root, NodeFilter.SHOW_TEXT).nextNode()
        document.addEventListener("selectionchange", function told(event) {
          if (!event.isTrusted) return // cursor.js sends its own
          document.removeEventListener("selectionchange", told)
          done()
        })
        getSelection().setBaseAndExtent(text, 0, text, offset)
      JS
    rescue Selenium::WebDriver::Error::ScriptTimeoutError
      flunk "The browser told of no change after a drag to #{offset}."
    end

    # How often cursor.js spoke for the browser, whose own events are trusted.
    def times_told
      page.execute_script("window.told = 0; document.addEventListener('selectionchange', window.count = event => { if (!event.isTrusted) window.told++ })")
      yield
      page.evaluate_script("(document.removeEventListener('selectionchange', window.count), window.told)")
    end

    def assert_editor_selection(text)
      assert wait_until { page.evaluate_script(<<~JS, @editor) == text }
        (editor => {
          const state = editor.closest("lexxy-editor").editor.getEditorState()
          return state.read(() => state._selection?.getTextContent())
        })(arguments[0])
      JS
    end

    def assert_lines(*expected)
      wait_until { lines == expected }
    ensure
      assert_equal expected, lines
    end

    def lines = page.evaluate_script("[...arguments[0].querySelectorAll(':scope > p')].map(line => line.textContent)", @editor)

    def wait_until
      deadline = Capybara.default_max_wait_time.seconds.from_now
      sleep 0.05 until (met = yield) || Time.current > deadline
      met
    end
end

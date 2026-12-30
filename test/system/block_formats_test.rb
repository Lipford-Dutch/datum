require "application_system_test_case"

# Choosing a heading, Normal, a list or Quote leaves the cursor, or what was
# selected, where it was (block_formats.js), so typing on goes there.
class BlockFormatsSystemTest < ApplicationSystemTestCase
  setup { sign_in_as members(:editor) }

  test "typing goes on where the cursor was, whichever format is chosen" do
    edit "<p>word next</p>"
    { "heading-large" => "h2", "heading-small" => "h4", "paragraph" => "p", "unordered-list" => "ul > li", "ordered-list" => "ol > li", "quote" => "blockquote > p" }.each do |format, tag|
      write "<#{format == "paragraph" ? "h2" : "p"}>word next</#{format == "paragraph" ? "h2" : "p"}>"
      select_text "word next", 4
      choose_format format
      assert_text_in tag, "word next"
      type "X"
      assert_text_in tag, "wordX next"
    end
  end

  test "what was selected stays selected, over two lines, and through Undo and Redo" do
    edit "<p>word next</p><p>two more</p>"
    select_text "word next", 5, "two more", 3
    choose_format "heading-large"
    assert_text_in "h2", "word next", "two more"
    assert_selected "next\ntwo"

    find(".page-form [name=undo]").click
    assert_text_in "p", "word next", "two more"
    assert_selected "next\ntwo"

    find(".page-form [name=redo]").click
    assert_text_in "h2", "word next", "two more"
    assert_selected "next\ntwo"
  end

  test "turning a list and a quote off again leaves the cursor too" do
    edit "<p>word next</p>"
    { "unordered-list" => "ul > li", "quote" => "blockquote > p" }.each do |format, tag|
      write "<p>word next</p>"
      select_text "word next", 4
      choose_format format
      assert_text_in tag, "word next"
      choose_format format
      assert_text_in ":scope > p", "word next"
      type "X"
      assert_text_in ":scope > p", "wordX next"
    end
  end

  { "heading-large" => "h2", "unordered-list" => "ul > li" }.each do |format, tag|
    test "a cursor right after a mention stays there: #{format}" do
      edit "<p>ask #{mention(members(:viewer))}</p>"
      assert_selector ".page-form [contenteditable] > p action-text-attachment"
      select_until_heard 2, 2, "const from = editor.querySelector('p'), to = from"
      choose_format format
      assert_selector ".page-form #{tag} action-text-attachment"
      type "X"
      wait_until { texts(tag).sole.end_with?("X") }
      assert_match(/\Aask .+X\z/, texts(tag).sole)
    end
  end

  test "the comment editor's list button leaves the cursor too" do
    visit page_path(pages(:handbook))
    @editor = rich_text_editor(".comment-form")
    @editor.click
    @editor.send_keys "word next"
    select_text "word next", 4
    find(".comment-form [name=unordered-list]").click
    assert_text_in "ul > li", "word next"
    type "X"
    assert_text_in "ul > li", "wordX next"
  end

  private
    def edit(body)
      pages(:handbook).update!(body:)
      visit page_path(pages(:handbook), edit: "body")
      @editor = rich_text_editor(".page-form")
      @editor.click
    end

    def write(body)
      page.execute_script("arguments[0].closest('lexxy-editor').value = arguments[1]; arguments[0].focus()", @editor, body)
      assert_selector ".page-form [contenteditable] > *", count: 1
    end

    # Selects from one place in the text to another, or puts the cursor there.
    def select_text(from, start, to = from, finish = start)
      select_until_heard start, finish, <<~JS, from, to
        const texts = document.createTreeWalker(editor, NodeFilter.SHOW_TEXT), found = {}
        while (texts.nextNode()) found[texts.currentNode.data] = texts.currentNode
        const [ from, to ] = [ found[given[0]], found[given[1]] ]
      JS
    end

    # Lexical takes the first new selection after a change for its own doing and
    # passes over it. So it is set again, from elsewhere, until the editor has it.
    def select_until_heard(start, finish, places, *given)
      heard = nil
      wait_until do
        page.execute_script(<<~JS, @editor, start, finish, *given)
          const [ editor, start, finish, ...given ] = arguments
          #{places}
          getSelection().collapse(editor, 0)
          if (from && to) getSelection().setBaseAndExtent(from, start, to, finish)
        JS
        sleep 0.05
        (heard = selection("[ selection?.anchor.offset, selection?.focus.offset ]")) == [ start, finish ]
      end
      assert_equal [ start, finish ], heard
    end

    def choose_format(name)
      button = find(".page-form [name=#{name}]", visible: :all)
      find(".page-form [name=format]").click unless button.visible?
      button.click
    end

    def type(text) = page.driver.browser.action.send_keys(text).perform

    def assert_selected(text)
      wait_until { selection("selection?.getTextContent()") == text }
      assert_equal text, selection("selection?.getTextContent()")
    end

    def selection(what)
      page.evaluate_script(<<~JS, @editor)
        (editor => {
          const state = editor.closest("lexxy-editor").editor.getEditorState(), selection = state._selection
          return state.read(() => #{what})
        })(arguments[0])
      JS
    end

    def assert_text_in(selector, *expected)
      wait_until { texts(selector) == expected }
      assert_equal expected, texts(selector)
    end

    def texts(selector) = page.evaluate_script("[...arguments[0].querySelectorAll(arguments[1])].map(line => line.textContent)", @editor, selector)

    def wait_until
      deadline = Capybara.default_max_wait_time.seconds.from_now
      sleep 0.05 until (met = yield) || Time.current > deadline
      met
    end
end

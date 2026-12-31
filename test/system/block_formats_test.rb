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

  test "a second press on a format button still works after a save updates body_version" do
    edit "<p>word next</p>"
    select_text "word next", 4
    before = page.evaluate_script("Number(document.querySelector(\".page-form input[name='page[body_version]']\").value)")

    a_moment_later
    page.execute_script(<<~JS)
      window.at = performance.now() + window.eventsAhead
      window.addEventListener("pointerdown", () => { window.at += 250 }, true)
      Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return window.at } })
    JS

    choose_format "quote"
    assert_text_in "blockquote > p", "word next"

    page.execute_script("document.querySelector('.body-editor').requestSubmit()")
    assert_selector "#save-status", text: "Saved"
    assert_equal before + 1, page.evaluate_script("Number(document.querySelector(\".body-editor input[name='page[body_version]']\").value)")

    choose_format "quote"
    assert_text_in ":scope > p", "word next"
    type "X"
    assert_text_in ":scope > p", "wordX next"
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

  TABLE = "<table><tbody><tr><td><p>one</p></td><td><p>two</p></td></tr></tbody></table>"

  # Lexxy freezes the page on the first two, leaves an empty quote in the cell on
  # the third, and empties the table on the others (#256).
  {
    "a table alone, all selected" => [ TABLE ],
    "a table first, all selected" => [ "#{TABLE}<p>after</p>" ],
    "out of a cell to the text below" => [ "#{TABLE}<p>after</p>", "two", "after" ],
    "from the text above into a table" => [ "<p>before</p>#{TABLE}", "before", "one" ],
    "from the text above through a table" => [ "<p>before</p>#{TABLE}", "before", "two" ],
    "from the text above a table to the text below" => [ "<p>before</p>#{TABLE}<p>after</p>", "before", "after" ]
  }.each do |name, (body, from, to)|
    test "Quote does nothing across a table's edge: #{name}" do
      edit body
      from ? select_across(from, to) : @editor.send_keys([ SELECT_ALL, "a" ])
      assert wait_until { selection("selection?.getTextContent()").to_s.include?(to || "two") }, "the editor did not hear the selection"
      before = lines
      quote_or_time_out
      assert_equal before, lines
      assert_equal %w[ one two ], texts("td")
    end
  end

  test "Quote inside one cell quotes the line there" do
    edit "#{TABLE}<p>after</p>"
    select_text "one", 1
    choose_format "quote"
    assert_text_in "td > blockquote > p", "one"
    assert_equal %w[ one two ], texts("td")
    type "X"
    assert_text_in "td > blockquote > p", "oXne"
  end

  # Lexxy deletes the words here (#256).
  {
    "a table alone, all selected" => [ TABLE ],
    "a table below an empty line, all selected" => [ "<p><br></p>#{TABLE}" ],
    "from the end of the line above a table to the start of the line below" => [ "<p>before</p>#{TABLE}<p>after</p>", "before", 6, "after", 0 ]
  }.each do |name, (body, from, start, to, finish)|
    test "Code block does nothing when only a table is selected: #{name}" do
      edit body
      from ? select_text(from, start, to, finish) : @editor.send_keys([ SELECT_ALL, "a" ])
      assert wait_until { selection("selection?.getTextContent()").to_s.include?("two") }, "the editor did not hear the selection"
      before = lines
      choose_format "code"
      assert_equal before, lines
      assert_equal %w[ one two ], texts("td")
    end
  end

  # Only the API stores a table inside a cell; the editor makes none.
  {
    "side by side" => "</td><td>",
    "one above the other" => "</td></tr><tr><td>"
  }.each do |name, between|
    test "Code block does nothing from a table in one cell to a table in another: #{name}" do
      inner = [ "alpha bravo", "juliet kilo" ].map { |words| "<p>#{words}</p><table><tbody><tr>#{words.split.map { "<td><p>#{it}</p></td>" }.join}</tr></tbody></table>" }
      edit "<p>before</p><table><tbody><tr><td>#{inner.join(between)}</td></tr></tbody></table><p>after</p>"
      select_text "alpha", 2, "juliet", 3
      before = lines
      choose_format "code"
      assert_equal before, lines
      assert_equal %w[ alpha bravo juliet kilo ], texts("td td")
    end
  end

  test "Code block inside one cell takes a table in it along, with every word" do
    edit "<table><tbody><tr><td><p>outer</p>#{TABLE}</td><td><p>beside</p></td></tr></tbody></table>"
    select_across "outer", "one"
    assert wait_until { selection("selection?.getTextContent()").to_s.include?("two") }, "the editor did not hear the selection"
    choose_format "code"
    assert_text_in "td > code", "outeronetwo"
    assert_text_in "td > p", "beside"
  end

  test "Code block turns a table and the text beside it into code, with every word" do
    edit "<p>before</p>#{TABLE}<p>after</p>"
    select_text "before", 0, "after", 5
    choose_format "code"
    assert_text_in "code", "beforeonetwoafter"
    assert_empty texts("table")
  end

  private
    # A page that freezes would hold up the whole run. A script timeout does not
    # end it: the browser cannot answer while the page is stuck, so the driver
    # goes on waiting. Lexical looks up nodes in a Map for as long as it is stuck,
    # so those stop working after a few seconds here, which ends it.
    def quote_or_time_out
      froze = page.evaluate_async_script(<<~JS, find(".page-form [name=quote]"))
        const [ quote, done ] = arguments, get = Map.prototype.get, end = performance.now() + 3000
        let froze = false
        Map.prototype.get = function (key) {
          if (performance.now() < end) return get.call(this, key)
          froze = true
          throw new Error("Quote froze the page")
        }
        try { quote.click() } finally { setTimeout(() => { Map.prototype.get = get; done(froze) }, 100) }
      JS
      assert_not froze, "Quote froze the page"
    end

    # Every element in the text with what is in it, without its classes.
    def lines = page.evaluate_script("[...arguments[0].querySelectorAll('*')].map(line => [ line.localName, line.textContent ])", @editor)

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

    # The editor widens a selection that ends in a table to the whole of it, so
    # its ends are not the ones given here.
    def select_across(from, to)
      page.execute_script(<<~JS, @editor, from, to)
        const [ editor, from, to ] = arguments, texts = document.createTreeWalker(editor, NodeFilter.SHOW_TEXT), found = {}
        while (texts.nextNode()) found[texts.currentNode.data] = texts.currentNode
        getSelection().setBaseAndExtent(found[from], 1, found[to], to.length)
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

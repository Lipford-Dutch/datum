require "application_system_test_case"

# A comment written or edited and not sent yet asks before it is left
# (comment_forms.js, leaving.js).
class UnsentCommentsTest < ApplicationSystemTestCase
  LAYOUTS = %w[grid board calendar].freeze
  # Controllers come one by one after the page, the editor before them all: with
  # these not there yet, a comment is as safe as with them.
  CONTROLLERS = { "" => nil, ", before the controllers come" => %r{/controllers/(?!grid|board|calendar)\w+_controller} }.freeze
  KINDS = { "a new comment" => "Your comment is not posted.", "an edit" => "Your changes to a comment are not saved." }.freeze

  # Answers "not found" for the asset files whose path matches.
  module Missing
    class << self
      attr_accessor :pattern
    end

    def call(env)
      Missing.pattern&.match?(env["PATH_INFO"]) ? [ 404, {}, [] ] : super
    end
  end
  Propshaft::Server.prepend(Missing)

  setup do
    @jobs = create_jobs_table
    @day = add_field(@jobs.table, "Day", "date")
    @jobs.table.live_rows.each { |row| Rows::Write.new(members(:owner)).update(row, { @jobs.status.key => "Open", @day.key => "2026-11-10" }) }
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Deck", @jobs.status.key => "Open", @day.key => "2026-11-10" })
    @jobs.table.live_rows.each { |row| comment!(members(:editor), row, "<p>First words</p>") }
    @page = pages(:handbook)
    @comment = comment!(members(:editor), @page, "<p>First words</p>")
    sign_in_as members(:editor)
  end

  %w[Comment Save Cancel].each do |action|
    LAYOUTS.each do |layout|
      test "focus after #{action} lets the panel step: #{layout}" do
        open_middle_row layout
        here = row_shown
        finish_comment action, keyboard: layout == "board"
        alt :down
        assert_selector ".row-panel__pos", text: "3 of 3"
        assert_no_selector ".row-panel[aria-busy]"
        alt :up
        assert_selector ".row-panel form#row_values[action='#{here[1]}']"
        assert_no_selector ".row-panel[aria-busy]"
        assert_equal here, row_shown
      end
    end

    test "focus after #{action} on a page and a row's own page" do
      visit page_path(@page)
      finish_comment action, keyboard: true
      visit page_path(@jobs.roof)
      @comment = @jobs.roof.comments.first
      finish_comment action, keyboard: false
    end
  end

  LAYOUTS.product(KINDS.to_a).each do |layout, (kind, said)|
    test "#{kind} in a row's panel asks before the panel goes on or closes: #{layout}" do
      open_middle_row layout
      here = row_shown
      write kind
      { "the next row" => -> { alt :down }, "the previous row" => -> { alt :up },
        "Next" => -> { click_on "Next row" }, "Close" => -> { within(".row-panel__head") { click_on "Close" } },
        "Escape" => -> { page.driver.browser.action.send_keys(:escape).perform },
        "Escape in its head" => -> { find(".row-panel__head a", text: "Open as a page").send_keys(:escape) } }.each do |way, go|
        editor(kind).click
        address, cursor = page.current_url, active_row
        go.call
        assert_question "Close without saving? #{said}", way
        answer "Cancel"
        assert_equal here, row_shown, way
        assert_equal address, page.current_url, way
        assert_equal [ cursor ], [ active_row ], way
        assert_no_selector ".row-panel[aria-busy], .row-panel [inert]"
        editor(kind).click if [ "Next", "Close", "Escape in its head" ].include?(way) # the focus is back on the button
        page.driver.browser.action.send_keys("!").perform # and the cursor where it was
        assert_match(/a draft!+\z/, editor(kind).text, way)
      end
      alt :down
      assert_question "Close without saving? #{said}", "going on"
      answer "Close without saving"
      settled { row_shown != here }
      assert_not_equal here, row_shown
      within(".row-panel__head") { click_on "Close" }
      assert_no_selector ".row-panel", visible: true
      assert_equal 4, Comment.count
      assert Comment.all.all? { it.body.to_plain_text == "First words" }
    end
  end

  LAYOUTS.product(KINDS.to_a).each do |layout, (kind, said)|
    test "#{kind} in a row's panel asks before the controllers come: #{layout}" do
      without CONTROLLERS.values.last
      open_middle_row layout
      here = row_shown
      write kind
      { "the next row" => -> { alt :down }, "Next" => -> { click_on "Next row" }, "Close" => -> { within(".row-panel__head") { click_on "Close" } } }.each do |way, go|
        go.call
        assert_question "Close without saving? #{said}", way
        answer "Cancel"
        assert_equal here, row_shown, way
        assert_match(/a draft\z/, editor(kind).text, way)
        editor(kind).click
      end
      alt :down
      assert_question "Close without saving? #{said}", "going on"
      answer "Close without saving"
      settled { row_shown != here }
      assert_not_equal here, row_shown
    end
  end

  KINDS.to_a.product(CONTROLLERS.to_a).each do |(kind, said), (when_, missing)|
    test "#{kind} on a page asks before a link, Back and closing the tab#{when_}" do
      without missing
      visit page_path(pages(:projects))
      within("#sidebar_tree") { click_on "Handbook" }
      assert_current_path page_path(@page)
      write kind
      { "a link" => -> { within("#sidebar_tree") { click_on "Projects" } }, "Back" => -> { page.go_back } }.each do |way, go|
        go.call
        assert_question "Leave without saving? #{said}", way
        answer "Cancel"
        assert_current_path page_path(@page)
        assert_match(/a draft\z/, editor(kind).text)
      end
      # Loading the tab anew asks in the browser's own words, which the driver
      # answers itself: the page notes that it was asked for.
      page.execute_script("addEventListener('beforeunload', event => sessionStorage.setItem('asked', event.defaultPrevented)); setTimeout(() => location.reload())")
      settled { page.evaluate_script("sessionStorage.getItem('asked')") == "true" }
      assert_equal "true", page.evaluate_script("sessionStorage.getItem('asked')")
      page.refresh
      write kind
      page.go_back
      assert_question "Leave without saving? #{said}", "Back"
      answer "Leave"
      assert_current_path page_path(pages(:projects))
    end
  end

  # The browser puts the fields of a form back by itself, after a reload and on
  # Back to a page it loads again. It does not do so for the editor, which
  # opens with the server's text: nothing to ask about until it is written in.
  test "what the browser puts back after a reload or on Back is not a comment being written" do
    { "a reload" => -> { page.refresh },
      "Back" => -> { page.execute_script("location.href = arguments[0]", page_path(pages(:projects))); assert_field "Title", with: "Projects"; page.go_back } }.each do |way, go|
      KINDS.each do |kind, said|
        visit page_path(@page)
        write kind
        here = page.evaluate_script("window.here = performance.timeOrigin")
        go.call
        assert_field "Title", with: "Handbook"
        assert_not_equal here, page.evaluate_script("performance.timeOrigin"), "#{way}: the page was not loaded again"
        assert_nil page.evaluate_script("window.here"), "#{way}: the browser kept the page"
        open_editor(kind).click
        kind == "an edit" ? assert_selector("lexxy-editor", text: "First words") : assert_selector(".comment", text: "First words")
        assert_no_selector "lexxy-editor", text: "a draft"
        assert_leaves "#{kind}, #{way}"

        visit page_path(@page)
        write kind
        go.call
        assert_field "Title", with: "Handbook"
        write kind
        within("#sidebar_tree") { click_on "Projects" }
        assert_question "Leave without saving? #{said}", "#{kind}, written after #{way}"
        answer "Leave"
        assert_current_path page_path(pages(:projects))
      end
    end
  end

  CONTROLLERS.each do |when_, missing|
    test "nothing written, only spaces, and an edit untouched or typed back ask nothing#{when_}" do
      without missing
      { "a new comment" => [ "", "   " ], "an edit" => [ "", "xy" ] }.each do |kind, words|
        words.each do |typed|
          visit page_path(@page)
          open_editor kind
          editor(kind).click
          page.driver.browser.action.send_keys(:end, typed).perform
          typed.strip.size.times { page.driver.browser.action.send_keys(:backspace).perform }
          assert_leaves "#{kind}, #{typed.inspect}"
        end
      end
    end
  end

  # The editor for a comment takes mentions only, and drops what else an older
  # comment holds as it opens: that is not a change of the member's.
  test "an edit untouched asks nothing when the comment holds a file or a view" do
    file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "notes.txt", content_type: "text/plain")
    { "a file" => [ file, "text/plain" ], "a view" => [ @jobs.table.views.first, Embeds::CONTENT_TYPE ] }.each do |held, (thing, type)|
      html = %(<p>First words</p><action-text-attachment sgid="#{thing.attachable_sgid}" content-type="#{type}"></action-text-attachment>)
      ActionText::RichText.where(record_type: "Comment").update_all(body: html)
      visit page_path(@page)
      open_editor "an edit"
      opened = page.evaluate_script("document.querySelector('##{comment_here} lexxy-editor').value")
      assert_includes opened, "First words"
      assert_not_includes opened, "action-text-attachment", held
      assert_leaves held

      without CONTROLLERS.values.last
      visit page_path(@page)
      open_editor "an edit"
      assert_leaves "#{held}, before the controllers come"
      visit page_path(@page)
      open_editor("an edit").click
      page.driver.browser.action.send_keys("x").perform
      within("#sidebar_tree") { click_on "Projects" }
      assert_question "Leave without saving? #{KINDS["an edit"]}", "#{held}, one letter written"
      answer "Leave"
      assert_current_path page_path(pages(:projects))
      without nil

      { "the next row" => -> { alt :down }, "Close" => -> { within(".row-panel__head") { click_on "Close" } } }.each do |way, go|
        open_middle_row "grid"
        here = row_shown
        open_editor("an edit").click
        go.call
        settled { page.has_no_selector?(".row-panel", visible: true, wait: 0) || row_shown != here }
        assert_no_selector "dialog.dialog--confirm"
        way == "Close" ? assert_no_selector(".row-panel", visible: true) : assert_not_equal(here, row_shown, held)
      end
    end
  end

  KINDS.each do |kind, said|
    test "#{kind} left behind for a row that cannot be opened asks again once more is written" do
      open_middle_row "grid"
      here = row_shown
      write kind
      page.execute_script(<<~JS)
        window.send = window.fetch
        window.fetch = (url, options) => /^\\/pages\\/\\d+$/.test(new URL(url.url || url, location.href).pathname) ? Promise.reject(new TypeError("Failed to fetch")) : send(url, options)
      JS
      2.times do |again|
        alt :down
        assert_question "Close without saving? #{said}", "asked #{again + 1}"
        answer "Close without saving"
        assert_selector ".grid-footer__status", text: "The row could not be opened."
        assert_no_selector ".row-panel[aria-busy], .row-panel [inert]"
        assert_equal here, row_shown
        editor(kind).click
        page.driver.browser.action.send_keys(:end, " and more").perform
        assert_match(/a draft#{" and more" * (again + 1)}\z/, editor(kind).text)
      end
      page.execute_script("window.fetch = window.send")
      alt :down
      assert_question "Close without saving? #{said}", "at last"
      answer "Cancel"
      assert_match(/a draft and more and more\z/, editor(kind).text)
    end
  end

  test "a comment just posted or saved asks nothing, one refused still does" do
    visit page_path(@page)
    write "a new comment"
    click_on "Comment"
    assert_selector ".comment__body", text: "a draft"
    assert_leaves "posted"

    visit page_path(@page)
    open_editor "an edit"
    editor("an edit").click
    page.driver.browser.action.send_keys(:end, " and more").perform
    within("#comment_#{@comment.id}") { click_on "Save" }
    assert_selector ".comment__body", text: "First words and more"
    assert_leaves "saved"

    visit page_path(@page)
    KINDS.each do |kind, said|
      write kind
      page.execute_script("window.send = window.fetch; window.fetch = (url, options) => options?.method && options.method.toUpperCase() !== 'GET' ? Promise.reject(new TypeError('Failed to fetch')) : send(url, options)")
      within(kind == "an edit" ? "#comment_#{@comment.id}" : "#comment_form_#{@page.id}") { find("[type=submit]").click }
      page.execute_script("window.fetch = window.send")
      within("#sidebar_tree") { click_on "Projects" }
      assert_question "Leave without saving? #{said}", "no connection"
      answer "Leave"
      assert_current_path page_path(pages(:projects))
      visit page_path(@page)
    end

    write "an edit"
    Comments::Write.new(members(:owner)).delete(@comment)
    within("#comment_#{@comment.id}") { click_on "Save" }
    assert_selector "#comment_#{@comment.id} [role=alert]", text: "This comment was deleted"
    within("#sidebar_tree") { click_on "Projects" }
    assert_question "Leave without saving? Your changes to a comment are not saved.", "refused"
  end

  # The form comes back with a new editor, which opens a frame later.
  KINDS.each do |kind, said|
    test "#{kind} refused asks from the moment it is back" do
      visit page_path(@page)
      write kind
      page.execute_script("document.querySelector('.lexxy-editor__content:focus').closest('lexxy-editor').value = `<p>${'long '.repeat(30000)}</p>`")
      page.execute_script(<<~JS)
        new MutationObserver((_, observer) => {
          const editor = document.querySelector(".comment-form:has([role=alert]) lexxy-editor")
          if (!editor) return
          observer.disconnect()
          window.open = Boolean(editor.querySelector("[data-lexical-editor]"))
          document.querySelector("#sidebar_tree a[href='#{page_path(pages(:projects))}']").click()
        }).observe(document.body, { childList: true, subtree: true })
      JS
      within(kind == "an edit" ? "#comment_#{@comment.id}" : "#comment_form_#{@page.id}") { find("[type=submit]").click }
      assert_question "Leave without saving? #{said}", "refused"
      assert_equal false, page.evaluate_script("window.open"), "the editor was open already"
      answer "Cancel"
      assert_current_path page_path(@page)
      assert_selector ".comment-form [role=alert]", text: "long"
      assert_match(/\Along long/, editor(kind).text)
    end
  end

  test "with a field unsaved too, one question names the field's reason" do
    open_middle_row "grid"
    write "a new comment"
    page.execute_script("window.send = window.fetch; window.fetch = (url, options) => options?.method && options.method.toUpperCase() !== 'GET' ? Promise.reject(new TypeError('Failed to fetch')) : send(url, options)")
    find(".row-panel [data-key='#{@jobs.price.key}'] input").set("77")
    alt :down
    assert_question "Close without saving?", "both"
    assert_selector "dialog.dialog--confirm", count: 1
    said = find("dialog.dialog--confirm").text
    assert_no_match(/comment/, said)
    answer "Close without saving"
  end

  teardown { without nil if Missing.pattern }

  private
    def finish_comment(action, keyboard:)
      posting = action == "Comment"
      write(posting ? "a new comment" : "an edit")
      scope = posting ? "#{place}.activity > .comment-form" : "##{comment_here}"
      control = find(scope).find(:link_or_button, action)
      keyboard ? control.send_keys(:enter) : control.click
      if posting
        assert_selector "#{place}.comment__body", text: "a draft"
        assert_selector "#{scope} [data-lexical-editor]:focus", exact_text: ""
      else
        assert_selector "#{scope} .comment__body", exact_text: action == "Save" ? "First words a draft" : "First words"
        assert_selector "#{scope} a:focus", text: "Edit"
      end
    end

    # The pages opened from here on do without the scripts that match.
    def without(pattern)
      Missing.pattern = pattern
      page.driver.browser.execute_cdp("Network.enable")
      page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: pattern.present?)
    end

    def open_middle_row(layout)
      view = Views::Edit.new(members(:owner), @jobs.table).create({ "layout" => layout, "name" => "Another", "date_field" => (@day.key if layout == "calendar") }.compact).view
      visit page_view_path(@jobs.table, view, **(layout == "calendar" ? { month: "2026-11" } : {}))
      place = layout == "grid" ? "[role=row][data-row]" : "[data-row]"
      assert_selector place, minimum: 3
      row = all(place).map { it["data-row"] }.uniq[1]
      find("[data-row='#{row}']", match: :first).hover # the grid's open button shows on the hovered row
      layout == "grid" ? find("[role=row][data-row='#{row}'] [data-open]").click : find("[data-row='#{row}']", match: :first).click
      assert_selector ".row-panel form#row_values[action='/pages/#{row}/values']"
      assert_selector ".row-panel__pos", text: "2 of 3"
      assert_no_selector ".row-panel[aria-busy]"
    end

    def place = page.has_selector?(".row-panel", wait: 0) ? ".row-panel " : ""

    # Until the page's scripts are there, Edit is a plain link to a page of its own.
    def open_editor(kind)
      settled { page.evaluate_script("Boolean(window.Turbo)") }
      find("#{place}##{comment_here} a", text: "Edit").click if kind == "an edit"
      editor(kind)
    end

    # The comment made in setup, whichever row or page is open.
    def comment_here = "comment_#{place.present? ? Comment.find_by(page_id: row_shown[1][/\d+/]).id : @comment.id}"

    def answer(with) = answer_confirm(with: with) { nil }

    # Drawn a frame before it takes typing, which data-lexical-editor says.
    def editor(kind) = find("#{place}#{kind == "an edit" ? "##{comment_here}" : ".activity > .comment-form"} lexxy-editor .lexxy-editor__content[data-lexical-editor]")

    def write(kind)
      open_editor(kind).click
      page.driver.browser.action.send_keys(:end, " a draft").perform
      assert_match(/a draft\z/, editor(kind).text)
    end

    def alt(key) = page.driver.browser.action.key_down(:alt).send_keys(key).key_up(:alt).perform

    def row_shown = page.evaluate_script("[ document.querySelector('.row-panel__title').textContent, document.querySelector('.row-panel form#row_values')?.getAttribute('action'), document.querySelector('.row-panel__pos').textContent ]")

    def active_row = page.evaluate_script("document.querySelector('[aria-colindex][tabindex=\"0\"]')?.closest('[data-row]')?.dataset.row")

    def assert_question(text, way)
      assert_selector "dialog.dialog--confirm", count: 1
      assert_equal text, find("dialog.dialog--confirm").text.lines.first(text.count("?") + (text.end_with?("?") ? 0 : 1)).map(&:strip).join(" "), way
    end

    def assert_leaves(why)
      within("#sidebar_tree") { click_on "Projects" }
      assert_current_path page_path(pages(:projects))
      assert_no_selector "dialog.dialog--confirm"
    end
end

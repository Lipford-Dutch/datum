require "application_system_test_case"

# What is made in the real editor is drawn with every class it is saved with,
# and every class datum's own views give it: one missing from BodyClasses is
# found here.
class BodyClassesSystemTest < ApplicationSystemTestCase
  setup do
    @page = pages(:handbook)
    @jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(@page, edit: "body")
    @editor = rich_text_editor(".page-form")
    @editor.click
  end

  test "lists, a table, code and struck words keep the classes they are saved with" do
    write_lists_code_and_table

    saved = saved_with("li.lexxy-nested-listitem > ul", "s", "pre[data-language=ruby]", "figure > table th")
    assert_equal %w[lexxy-content__table-cell--header lexxy-content__table-wrapper lexxy-nested-listitem], classes_in(saved).uniq.sort
    assert_drawn_whole saved
    assert_equal "none", page.evaluate_script("getComputedStyle(document.querySelector('.page-body li.lexxy-nested-listitem')).listStyleType")
  end

  test "an image, images side by side, a file, a view and a mention keep the classes datum's views give them" do
    write_attachments

    saved = saved_with("div > action-text-attachment + action-text-attachment", "action-text-attachment[content-type='image/png']", "action-text-attachment[filename='README.md']",
      "action-text-attachment[content-type='#{Mentions::CONTENT_TYPE}']", "action-text-attachment[content-type='#{Embeds::CONTENT_TYPE}']")
    assert_drawn_whole saved
    assert_selector ".page-body .attachment--png", count: 3
    assert_selector ".page-body .attachment-gallery--2 .attachment--png", count: 2
    assert_selector ".page-body .attachment--md .attachment__size"
    assert_selector ".page-body .mention", text: "@Olive Owner"
  end

  # BodyMarkup keeps a short list of attributes on saving, BodyClasses one of
  # classes on drawing: nothing the editor writes may be missing from either.
  test "one body with every format loses nothing when it is saved, and keeps every class when it is drawn" do
    recording_what_is_cleaned do |cleaned|
      write_attachments
      find("lexxy-editor .embed-card")
      @editor.send_keys(:enter)
      write_styled_words
      write_lists_code_and_table
      saved = saved_with("strong", "em", "u", "s", "mark[style*='color']", "mark[style*='background-color']", "a[href='https://example.com/plans?a=1&b=2']", "p code", "h2", "h3", "h4", "blockquote", "hr", "ol > li",
        "li.lexxy-nested-listitem > ul", "pre[data-language=ruby]", "figure > table th", "div > action-text-attachment + action-text-attachment",
        "action-text-attachment[filename='README.md']", "action-text-attachment[content-type='#{Mentions::CONTENT_TYPE}']", "action-text-attachment[content-type='#{Embeds::CONTENT_TYPE}']")
      assert_drawn_whole saved
      drawn = attributes_in(drawn_body)
      # The editor's second name for a code block's language: reading uses data-language alone.
      assert_equal [ [ "pre", "data-highlight-language", "ruby" ] ], attributes_in(saved).tally.reject { |each, count| drawn.count(each) >= count }.keys, "saved, but not drawn"
      assert_selector ".page-body .attachment-gallery--2 .attachment--png", count: 2
      assert_not_empty cleaned
      cleaned.each { |sent, stored| assert_equal sent, stored, "saving left something out" }
    end
  end

  private
    def write_lists_code_and_table
      @editor.send_keys("- first", :tab, :enter, "second", :enter, "third", :tab, :tab)
      leave_list
      @editor.send_keys("- plain", :enter, "deeper", :tab, :tab)
      leave_list
      press "strikethrough"
      @editor.send_keys("struck")
      press "strikethrough"
      @editor.send_keys(:enter)
      press "insertCodeBlock"
      @editor.send_keys("def x = 1")
      select "Ruby", from: "lexxy-code-language"
      @editor.send_keys(:down, :enter, :enter)
      press "insertTable"
    end

    def write_attachments
      attach "image", "public/icon.png"
      @editor.send_keys(:down, :enter, "between", :enter)
      attach "image", "public/icon.png", "public/icon.png"
      @editor.send_keys(:down, :enter)
      attach "file", "README.md"
      @editor.send_keys(:down, :enter)
      @editor.send_keys("@Olive")
      find(".lexxy-prompt-menu--visible [role=option]", text: "Olive Owner").click
      click_on "Insert a view"
      within("dialog[open]") do
        click_on "Jobs"
        click_on "All rows"
      end

      assert_selector "lexxy-editor .embed-card"
    end

    def write_styled_words
      %w[ bold italic underline ].each do |command|
        press command
        @editor.send_keys(command)
        press command
        @editor.send_keys(" ")
      end
      select_last_word("coloured") { click_highlight "color" }
      select_last_word("marked") { click_highlight "background-color" }
      select_last_word("linked") do
        find(".page-form lexxy-toolbar button[name=link]").click
        find(".page-form lexxy-link-dropdown input").fill_in(with: "https://example.com/plans?a=1&b=2").send_keys(:enter)
      end
      # In the middle of a line: typing on after code at its end would be code too.
      # By arrow keys: Home and End do not move the cursor on every Mac.
      @editor.send_keys(:enter, "inline code", *[ :left ] * " code".size, *[ [ :shift, :left ] ] * "inline".size)
      press "insertCodeBlock"
      assert_selector ".page-form lexxy-editor p code", exact_text: "inline"
      @editor.send_keys(:right, *[ :right ] * " code".size)
      { "##" => "h2", "###" => "h3", "####" => "h4" }.each do |marks, heading|
        @editor.send_keys(:enter, "#{marks} Heading")
        assert_selector ".page-form lexxy-editor #{heading}", exact_text: "Heading"
      end
      @editor.send_keys(:enter)
      @editor.send_keys("1. one", :enter, "two")
      leave_list
      @editor.send_keys("> quoted", *[ :enter ] * 3)
      press "insertHorizontalDivider"
      @editor.send_keys(:enter)
    end

    # Types word, runs the block with it selected, and goes on after it.
    def select_last_word(word)
      @editor.send_keys(word, *[ [ :shift, :left ] ] * word.size)
      yield
      @editor.send_keys(:right, " ")
    end

    def click_highlight(kind)
      find(".page-form lexxy-toolbar [name=highlight]").click
      find(".page-form lexxy-highlight-dropdown [name='#{kind}-1']").click
    end

    # Each body as it came to BodyMarkup and as it left, in the tests' own server.
    def recording_what_is_cleaned
      real, cleaned = BodyMarkup.method(:clean), []
      BodyMarkup.define_singleton_method(:clean) do |fragment|
        sent = fragment.to_html
        real.call(fragment).tap { cleaned << [ sent, it.to_html ] }
      end
      yield cleaned
    ensure
      BodyMarkup.define_singleton_method(:clean, real)
    end

    def press(command) = find("lexxy-toolbar [data-command=#{command}]", match: :first).click

    # Enter on an empty item moves it out a level, and at last out of the list.
    def leave_list = @editor.send_keys(*[ :enter ] * 5)

    def attach(button, *files)
      before = all("lexxy-editor action-text-attachment, lexxy-editor .attachment", minimum: 0).size
      attach_file(files.map { Rails.root.join(it) }, make_visible: true) { find("lexxy-toolbar [name=#{button}]").click }
      assert_selector "lexxy-editor .attachment", minimum: before + files.size, wait: 15
      assert_no_selector "lexxy-editor .attachment progress", wait: 15
    end

    # The stored body, once it holds each of these.
    def saved_with(*selectors)
      deadline = 15.seconds.from_now
      loop do
        body = Nokogiri::HTML5.fragment(ActionText::RichText.find_by(record: @page)&.body&.to_html.to_s)
        missing = selectors.reject { body.at_css(it) }
        return body if missing.empty?

        flunk "not saved: #{missing.to_sentence}, in #{body.to_html}" if Time.current > deadline
        sleep 0.1
      end
    end

    # Every class saved is drawn, and so is every one the views add: the same
    # classes, in order, as with nothing dropped.
    def assert_drawn_whole(saved)
      drawn = drawn_body
      assert_empty classes_in(saved).tally.reject { |name, count| classes_in(drawn).count(name) >= count }, "saved, but not drawn"
      assert_equal classes_in(with_every_class { drawn_body }), classes_in(drawn)
    end

    def drawn_body
      visit page_path(@page)
      Nokogiri::HTML5.fragment(page.evaluate_async_script(<<~JS))
        const done = arguments[0]
        fetch(location.href).then(answer => answer.text()).then(html => done(new DOMParser().parseFromString(html, "text/html").querySelector(".page-body .lexxy-content").innerHTML))
      JS
    end

    # The tests' server runs in this process.
    def with_every_class
      real = BodyClasses.method(:keep_known)
      BodyClasses.define_singleton_method(:keep_known) { |_| }
      yield
    ensure
      BodyClasses.define_singleton_method(:keep_known, real)
    end

    # What each element carries beside its classes; an attachment is drawn from datum's own view of it.
    def attributes_in(fragment)
      fragment.css("*").reject { it.name == ActionText::Attachment.tag_name }.flat_map do |node|
        node.attribute_nodes.reject { it.name == "class" }.map { |each| [ node.name, each.name, each.value.delete(" ;") ] }
      end
    end

    def classes_in(fragment) = fragment.css("[class]").flat_map { |node| node["class"].split }
end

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

    saved = saved_with("li.lexxy-nested-listitem > ul", "s", "pre[data-language=ruby]", "figure > table th")
    assert_equal %w[lexxy-content__table-cell--header lexxy-content__table-wrapper lexxy-nested-listitem], classes_in(saved).uniq.sort
    assert_drawn_whole saved
    assert_equal "none", page.evaluate_script("getComputedStyle(document.querySelector('.page-body li.lexxy-nested-listitem')).listStyleType")
  end

  test "an image, images side by side, a file, a view and a mention keep the classes datum's views give them" do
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
    saved = saved_with("div > action-text-attachment + action-text-attachment", "action-text-attachment[content-type='image/png']", "action-text-attachment[filename='README.md']",
      "action-text-attachment[content-type='#{Mentions::CONTENT_TYPE}']", "action-text-attachment[content-type='#{Embeds::CONTENT_TYPE}']")
    assert_drawn_whole saved
    assert_selector ".page-body .attachment--png", count: 3
    assert_selector ".page-body .attachment-gallery--2 .attachment--png", count: 2
    assert_selector ".page-body .attachment--md .attachment__size"
    assert_selector ".page-body .mention", text: "@Olive Owner"
  end

  private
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

    def classes_in(fragment) = fragment.css("[class]").flat_map { |node| node["class"].split }
end

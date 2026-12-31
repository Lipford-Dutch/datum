require "application_system_test_case"

# Editing an old comment that holds a file or an embedded view: the form says
# before anything is typed what saving removes (#282).
class CommentNotKeptTest < ApplicationSystemTestCase
  setup do
    @page = pages(:handbook)
    table = Page.add_table(created_by: members(:owner), title: "Jobs")
    @view = Views::Edit.new(members(:owner), table).create("name" => "Open").view
    @file, @gone = %w[ plan.txt gone.txt ].map { |name| ActiveStorage::Blob.create_and_upload!(io: StringIO.new(name), filename: name) }
    @mention = tag(members(:owner))
    sign_in_as members(:editor)
  end

  test "the form says what saving removes, and saving removes that and nothing else" do
    gone = tag(@gone)
    @gone.destroy!
    { tag(@file) => "a file", gone => "a file", tag(@view) => "an embedded view", tag(@file) + tag(@view) => "a file and an embedded view" }.each do |held, named|
      comment = old_comment("<p>Hi #{@mention} <strong>there</strong></p>#{held}<p>After</p>")
      editing(comment) do
        assert_selector "[role=note]", text: "This comment has #{named} that cannot be kept when you edit it here."
        assert_selector "lexxy-editor .mention"
        a_moment_later # the form opens where Edit was
        click_on "Save"
        assert_selector ".comment__head", text: "(edited)"
        assert_selector ".comment__body", text: /Hi\s*@Olive Owner\s*there\s*After/
      end
      stored = comment.reload.body.body
      assert_equal [ members(:owner) ], stored.attachables
      assert_equal [ "there" ], stored.fragment.find_all("strong").map(&:text)
    end
  end

  test "one with nothing but a file is saved once something is written" do
    comment = old_comment(tag(@file))
    editing(comment) do
      assert_selector "[role=note]", text: "Write something to save without it, or cancel to keep it."
      a_moment_later # the form opens where Edit was
      click_on "Save"
      assert_selector "[role=alert]", text: "Write something before posting."
      assert_selector "[role=note]", text: "Write something to save without it"
      assert_equal [ @file ], comment.reload.body.body.attachables
      rich_text_editor(".comment-form").click
      page.driver.browser.action.send_keys("Now words").perform
      a_moment_later
      click_on "Save"
      assert_selector ".comment__body", text: "Now words"
    end
    assert_empty comment.reload.body.body.attachables
  end

  test "Cancel leaves the comment whole" do
    comment = old_comment("<p>Hi #{@mention}</p>#{tag(@file)}#{tag(@view)}")
    before = comment.body.body.to_html
    editing(comment) do
      assert_selector "[role=note]"
      a_moment_later # the form opens where Edit was
      click_on "Cancel"
      assert_selector ".comment__body"
      assert_no_selector "lexxy-editor"
    end
    assert_equal before, comment.reload.body.body.to_html
    assert_not comment.edited?
  end

  test "a comment of words and mentions says nothing" do
    editing(old_comment("<p>Hi #{@mention}</p>")) do
      assert_selector "lexxy-editor .mention"
      assert_no_selector "[role=note]", wait: 0
    end
  end

  private
    def old_comment(html)
      Comments::Write.new(members(:editor)).create(@page, "<p>Before</p>").comment.tap do |comment|
        ActionText::RichText.where(record: comment).update_all(body: html)
        comment.reload
      end
    end

    def editing(comment, &)
      visit page_path(@page)
      settled { page.evaluate_script("Boolean(window.Turbo)") } # until then Edit opens a page of its own
      within("##{ActionView::RecordIdentifier.dom_id(comment)}") do
        click_on "Edit"
        yield
      end
    end

    def tag(thing) = %(<action-text-attachment sgid="#{thing.attachable_sgid}" content-type="#{thing.try(:attachable_content_type) || "text/plain"}"></action-text-attachment>)
end

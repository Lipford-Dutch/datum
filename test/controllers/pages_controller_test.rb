require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "signed out, a page sends the visitor to sign in" do
    get page_path(pages(:handbook))
    assert_redirected_to new_session_url
  end

  test "an editor sees the title in place, the body editor, the breadcrumb and the page controls" do
    sign_in_as members(:editor)
    get page_path(pages(:drawings))

    assert_response :success
    assert_equal [ "Projects", "Plans" ], css_select("nav.breadcrumb a").map { it.text.strip }
    assert_select "input[name='page[title]'][value='Drawings']"
    assert_select "lexxy-editor[name='page[body]']"
    assert_select "button", text: "Move to trash"
  end

  test "a viewer reads the page and sees no editing controls at all" do
    pages(:handbook).update!(body: "<h2>Welcome</h2><p>Read me</p>")
    sign_in_as members(:viewer)
    get page_path(pages(:handbook))

    assert_response :success
    assert_select "main h1", "Handbook"
    assert_select "main h2", "Welcome"
    # Only the comment box (M10): commenting is not editing.
    assert_select "main form:not(.comment-form)", false
    assert_select "main button", false
    assert_select "lexxy-editor:not(.comment-editor)", false

    get page_tree_path
    assert_select "button", false
    assert_select "[draggable=true]", false
  end

  test "an editor adds a page at the top level and inside a page" do
    sign_in_as members(:editor)

    assert_difference -> { Page.where(parent_id: nil).count } do
      post pages_path
    end
    assert_redirected_to page_path(Page.last)
    assert_equal members(:editor), Page.last.created_by

    post pages_path, params: { parent_id: pages(:plans).id }
    assert_equal pages(:plans), Page.last.parent
  end

  test "adding a page inside a page in the trash answers 404" do
    sign_in_as members(:editor)
    assert_no_difference -> { Page.count } do
      post pages_path, params: { parent_id: pages(:old_notes).id }
    end
    assert_response :not_found
  end

  test "the title saves on its own and leaves the body alone" do
    pages(:handbook).update!(body: "<p>Someone else's text</p>")
    sign_in_as members(:editor)
    patch page_path(pages(:handbook)), params: { page: { title: "Team handbook", body: "<p>Stale</p>" } }, as: :json

    assert_response :no_content
    assert_equal "Team handbook", pages(:handbook).reload.title
    assert_equal "Someone else's text", pages(:handbook).body.to_plain_text
  end

  test "a title that is too long is refused with a sentence" do
    sign_in_as members(:editor)
    patch page_path(pages(:handbook)), params: { page: { title: "x" * 300 } }, as: :json

    assert_response :unprocessable_entity
    assert_match(/Title is too long/, response.parsed_body["error"])
  end

  test "deleting a page moves it to the trash and goes to its parent" do
    sign_in_as members(:editor)
    delete page_path(pages(:plans))

    assert_redirected_to page_path(pages(:projects))
    assert pages(:plans).reload.trashed?
    get page_path(pages(:drawings))
    assert_response :not_found, "a page under a trashed page is in the trash too"
  end

  test "a viewer gets 404 on every write" do
    sign_in_as members(:viewer)
    page = pages(:handbook)

    post pages_path
    assert_response :not_found
    patch page_path(page), params: { page: { title: "Mine" } }
    assert_response :not_found
    delete page_path(page)
    assert_response :not_found
    patch page_move_path(page), params: { parent_id: pages(:projects).id }
    assert_response :not_found

    assert_equal "Handbook", page.reload.title
    assert_nil page.parent_id
    assert_not page.trashed?
  end

  test "home shows the most recently edited pages" do
    pages(:plans).update!(title: "Plans 2027")
    sign_in_as members(:viewer)
    get root_path

    assert_select "main h1", "Recently edited"
    assert_select "main .list__item a", count: 4
    assert_select "main .list__item:first-child a", "Plans 2027"
    assert_select "main", { text: /Old notes/, count: 0 }
  end

  test "home in an empty workspace prompts for the first page" do
    Page.delete_all
    sign_in_as members(:editor)
    get root_path

    assert_select "button", "Add the first page"
  end
end

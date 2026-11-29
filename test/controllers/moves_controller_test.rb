require "test_helper"

class MovesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:editor) }

  test "dragging sends JSON: nest a page before a sibling" do
    patch page_move_path(pages(:handbook)), params: { parent_id: pages(:projects).id, before_id: pages(:plans).id }, as: :json

    assert_response :no_content
    assert_equal [ pages(:handbook), pages(:plans) ], pages(:projects).children.to_a
  end

  test "the move dialog lists where a page can go, without the page and what is under it" do
    get edit_page_move_path(pages(:plans))

    assert_response :success
    options = css_select("select[name=parent_id] option").map { it.text.strip }
    assert_equal [ "Top level", "Projects", "Handbook" ], options
  end

  test "the move dialog moves to the top level, first" do
    patch page_move_path(pages(:drawings)), params: { parent_id: "", before_id: "first" }

    assert_redirected_to page_path(pages(:drawings))
    assert_equal pages(:drawings), Page.roots.ordered.first
  end

  test "move up and move down reorder among siblings" do
    patch page_move_path(pages(:handbook)), params: { parent_id: "", before_id: pages(:projects).id }
    assert_equal [ pages(:handbook), pages(:projects) ], Page.roots.untrashed.ordered.to_a

    get edit_page_move_path(pages(:handbook))
    assert_select "form[action='#{page_move_path(pages(:handbook))}'] button[disabled]", "Move up"
  end

  test "moving under itself or a descendant is refused with a sentence" do
    patch page_move_path(pages(:projects)), params: { parent_id: pages(:drawings).id }, as: :json

    assert_response :unprocessable_entity
    assert_equal "A page cannot move inside itself", response.parsed_body["error"]
    assert_nil pages(:projects).reload.parent_id
  end

  test "moving into a page the member may not see answers 404" do
    patch page_move_path(pages(:handbook)), params: { parent_id: pages(:old_notes).id }
    assert_response :not_found
    assert_nil pages(:handbook).reload.parent_id
  end

  test "a sibling id from another branch is not trusted: the page goes last" do
    patch page_move_path(pages(:handbook)), params: { parent_id: pages(:projects).id, before_id: pages(:drawings).id }, as: :json

    assert_equal [ pages(:plans), pages(:handbook) ], pages(:projects).children.to_a
  end
end

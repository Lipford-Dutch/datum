require "test_helper"

class MovesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:editor) }

  test "dragging sends JSON: nest a page before a sibling" do
    patch page_move_path(pages(:handbook)), params: { parent_id: pages(:projects).id, before_id: pages(:plans).id }, as: :json

    assert_response :no_content
    assert_equal [ pages(:handbook), pages(:plans) ], pages(:projects).children.to_a
  end

  test "the move dialog browses one branch at a time, starting from the page's parent, without the page itself" do
    get edit_page_move_path(pages(:plans))

    assert_response :success
    assert_equal [ "Top level", "Projects" ], css_select("nav.breadcrumb a").map { it.text.strip }
    assert_select ".dialog__list", false, "Plans is the only page inside Projects"
    assert_select "button[aria-label='Move into Projects, first']"

    get edit_page_move_path(pages(:plans), within: "")
    assert_equal [ "Projects", "Handbook" ], css_select(".dialog__place span:first-child").map(&:text)
    assert_select "button[aria-label='Move to the top level, last']"
  end

  test "the move dialog shows a wide branch 200 pages at a time" do
    now = Time.current
    Page.insert_all(250.times.map { { parent_id: pages(:projects).id, title: "Job #{it}", position: it + 1, created_by_id: members(:owner).id, created_at: now, updated_at: now } })

    get edit_page_move_path(pages(:handbook), within: pages(:projects).id)
    assert_select ".dialog__place", 200
    assert_select "a[href=?]", edit_page_move_path(pages(:handbook), within: pages(:projects).id, batch: 2), text: "Show more pages"

    get edit_page_move_path(pages(:handbook), within: pages(:projects).id, batch: 2)
    assert_select ".dialog__place", 51
  end

  test "the move dialog never lists a page the member may not see" do
    get edit_page_move_path(pages(:handbook), within: "")
    assert_select ".dialog__place", text: /Old notes/, count: 0

    get edit_page_move_path(pages(:handbook), within: pages(:old_notes).id)
    assert_response :not_found
  end

  test "the move dialog moves to the top level, first" do
    patch page_move_path(pages(:drawings)), params: { parent_id: "", before_id: "first" }

    assert_redirected_to page_path(pages(:drawings))
    assert_equal pages(:drawings), Page.where(parent_id: nil).ordered.first
  end

  test "move up and move down reorder among siblings" do
    patch page_move_path(pages(:handbook)), params: { parent_id: "", before_id: pages(:projects).id }
    assert_equal [ pages(:handbook), pages(:projects) ], Page.where(parent_id: nil).untrashed.ordered.to_a

    get edit_page_move_path(pages(:handbook))
    assert_select "form[action='#{page_move_path(pages(:handbook))}'] button[disabled]", "Move up"
    assert_select "form[action='#{page_move_path(pages(:handbook))}'] input[name=before_id][value='']"

    patch page_move_path(pages(:handbook)), params: { parent_id: "", before_id: "" }
    assert_equal [ pages(:projects), pages(:handbook) ], Page.where(parent_id: nil).untrashed.ordered.to_a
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

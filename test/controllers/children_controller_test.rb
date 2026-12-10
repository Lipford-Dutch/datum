require "test_helper"

class ChildrenControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:viewer) }

  test "a wide branch comes 200 pages at a time with a link to the next 200" do
    now = Time.current
    Page.insert_all(450.times.map { { parent_id: pages(:handbook).id, title: "Child #{it}", position: it, created_by_id: members(:owner).id, created_at: now, updated_at: now } })

    get page_children_path(pages(:handbook))
    assert_select "[data-page-name]", 200
    assert_select "a.tree__more[href=?]", page_children_path(pages(:handbook), batch: 2), text: "Show more pages"
    assert_select "[data-page-name]", { text: "Child 200", count: 0 }

    get page_children_path(pages(:handbook), batch: 3)
    assert_select "turbo-frame#page_children_#{pages(:handbook).id}_3"
    assert_select "[data-page-name]", 50
    assert_select "[data-page-name]", "Child 400"
    assert_select "a.tree__more", false
  end

  test "the top level is a branch like any other" do
    get root_page_children_path
    assert_select "turbo-frame#page_children_root [data-page-name]", %w[ Projects Handbook ].size
  end

  test "any batch, however large or odd, is answered" do
    sign_in_as members(:owner)
    [ "99999999999999999999999", [ "1" ], { a: "1" } ].each do |batch|
      get root_page_children_path, params: { batch: batch }
      assert_response :success, batch
      get edit_page_move_path(pages(:plans)), params: { batch: batch }
      assert_response :success, batch
    end
  end
end

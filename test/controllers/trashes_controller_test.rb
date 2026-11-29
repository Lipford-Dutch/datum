require "test_helper"

class TrashesControllerTest < ActionDispatch::IntegrationTest
  test "the trash lists trashed pages for an editor, with restore and delete for good" do
    sign_in_as members(:editor)
    get trash_path

    assert_select ".list__item", count: 1
    assert_select ".list__item", /Old notes/
    assert_select "button", "Restore"
    assert_select "button", "Delete for good"
    assert_select "button", { text: "Empty the trash", count: 0 }, "owners only"
  end

  test "restoring a page puts it back and opens it" do
    pages(:plans).trash
    sign_in_as members(:editor)
    post trash_page_restoration_path(pages(:plans))

    assert_redirected_to page_path(pages(:plans))
    assert_equal [ pages(:plans) ], pages(:projects).children.to_a
  end

  test "deleting for good removes the page" do
    sign_in_as members(:editor)
    delete trash_page_path(pages(:old_notes))

    assert_redirected_to trash_path
    assert_not Page.exists?(pages(:old_notes).id)
  end

  test "a page outside the trash cannot be restored or deleted for good" do
    sign_in_as members(:editor)
    post trash_page_restoration_path(pages(:handbook))
    assert_response :not_found
    delete trash_page_path(pages(:handbook))
    assert_response :not_found
    assert Page.exists?(pages(:handbook).id)
  end

  test "emptying the trash goes on past a page that cannot be deleted and says so" do
    stuck = Page.create!(created_by: members(:owner), title: "Stuck", trashed_at: 1.day.ago)
    (Page::Tree::WALK_LIMIT + 5).times.reduce(stuck) { |parent, i| Page.create!(parent: parent, created_by: members(:owner), title: "Under #{i}") }

    old_notes = pages(:old_notes).id
    sign_in_as members(:owner)
    delete trash_path

    assert_equal "1 page could not be deleted and is still in the trash. Everything else was deleted.", flash[:alert]
    assert Page.exists?(stuck.id)
    assert_not Page.exists?(old_notes)
  end

  test "owners empty the trash; editors get 404" do
    pages(:handbook).trash

    sign_in_as members(:editor)
    delete trash_path
    assert_response :not_found
    assert_equal 2, Page.trashed.count
    sign_out

    sign_in_as members(:owner)
    delete trash_path
    assert_redirected_to trash_path
    assert_equal 0, Page.trashed.count
    assert Page.exists?(pages(:projects).id)
  end
end

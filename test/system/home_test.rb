require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  setup { sign_in_as members(:editor) }

  test "the home page shows the wordmark and a skip link" do
    visit root_path

    assert_link "datum", class: "wordmark"
    assert_selector "a.skip-link[href='#main']", text: "Skip to content", visible: :all
    assert_selector "h1", text: "Recently edited"
  end

  test "at 360px nothing scrolls sideways and the sidebar opens behind a button" do
    page.current_window.resize_to(360, 740)
    visit root_path

    assert_no_selector "#sidebar"
    assert_no_sideways_scroll

    click_on "Show pages"
    assert_selector "#sidebar [role=treeitem]", text: "Projects"
    assert_button "Hide pages"
  ensure
    page.current_window.resize_to(1280, 800)
  end
end

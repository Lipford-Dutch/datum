require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  setup { sign_in_as members(:editor) }

  test "the home page shows the wordmark and a skip link" do
    visit root_path

    assert_link "datum", class: "wordmark"
    assert_selector "a.skip-link[href='#main']", text: "Skip to content", visible: :all
    assert_selector "h1", text: "Recently edited"
  end
end

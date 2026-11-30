require "application_system_test_case"

# The header's search box in a browser: / focuses it, results come as the
# member types, the arrow keys reach them, Escape closes them and Enter opens one.
class SearchTest < ApplicationSystemTestCase
  setup do
    handbook = pages(:handbook)
    handbook.update_body("<p>Bring a zephyr fan.</p>", version: handbook.body_version)
    sign_in_as members(:editor)
  end

  test "typing finds pages, the keys move through them, and a result opens" do
    visit root_path
    find("body").send_keys("/")
    assert_equal "header_search", page.evaluate_script("document.activeElement.id")

    find("#header_search").send_keys("zeph")
    assert_selector "#search_results .search-item__link", text: "Handbook"
    assert_selector "#search_results mark", text: "zephyr"

    find("#header_search").send_keys(:down)
    assert_equal "Handbook", page.evaluate_script("document.activeElement.querySelector('.search-item__title')?.textContent")
    find(:css, ":focus").send_keys(:escape)
    assert_no_selector "#search_results .search-item"
    assert_equal "header_search", page.evaluate_script("document.activeElement.id")

    find("#header_search").send_keys(:backspace, "h")
    find("#search_results .search-item__link", text: "Handbook")
    find("#header_search").send_keys(:down)
    find(:css, ":focus").send_keys(:enter)
    assert_selector "h1, input.page-title", wait: 10
    assert_current_path page_path(pages(:handbook))
  end
end

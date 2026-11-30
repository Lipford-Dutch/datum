require "test_helper"

# The search box and the results page, through HTTP.
class SearchesControllerTest < ActionDispatch::IntegrationTest
  setup do
    page = pages(:handbook)
    page.update_body("<p>Zephyr fans <b>on site</b>.</p>", version: page.body_version)
    plans = pages(:plans)
    plans.update_body("<p>Zephyr plan, private.</p>", version: plans.body_version)
    Sharing.new(members(:owner), plans).restrict
    @jobs = create_jobs_table
  end

  test "the header's results are grouped, each row with its table, and nothing restricted is named or counted" do
    sign_in_as members(:editor)
    get search_path(q: "zeph", frame: 1)
    assert_response :success
    assert_select "turbo-frame#search_results"
    assert_select "h2", text: "Pages (1)"
    assert_select "a.search-item__link[href=?]", page_path(pages(:handbook))
    assert_select "mark", text: "Zephyr"
    assert_not_includes response.body, "Plans"
    assert_not_includes response.body, "private"
    assert_select "a.search-results__all[href=?]", search_path(q: "zeph"), text: "See all 1 result"

    get search_path(q: "roof", frame: 1)
    assert_select "h2", text: "Rows (1)"
    assert_select ".search-item__table", text: "in Jobs"
  end

  test "the results page pages through a group, and says when nothing is found" do
    12.times { Page.add(created_by: members(:owner), title: "Quartz #{it}") }
    sign_in_as members(:viewer)
    get search_path(q: "quartz")
    assert_select "h2", text: "Pages (12)"
    assert_select ".search-item", 10
    assert_select "a[href=?]", search_path(q: "quartz", group: "pages", offset: 10), text: "More pages"
    get search_path(q: "quartz", group: "pages", offset: 10)
    assert_select ".search-item", 2
    get search_path(q: '"NEAR(*: title:')
    assert_response :success
    assert_includes response.body, "Nothing found for"
  end

  test "the header offers the search box to a member, and search needs one" do
    sign_in_as members(:viewer)
    get root_path
    assert_select "header form[role=search] input#header_search[aria-keyshortcuts]"
    sign_out
    get search_path(q: "zephyr")
    assert_redirected_to new_session_url
  end
end

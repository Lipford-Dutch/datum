require "test_helper"

class DuplicatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
  end

  test "an editor can duplicate a table structure-only and with rows" do
    sign_in_as members(:editor)
    assert_difference -> { Page.where(kind: "table").count }, 1 do
      post page_duplicate_path(@jobs.table), params: { name: "Jobs Copy", include_rows: "0" }
    end
    copy = Page.where(kind: "table").order(:id).last
    assert_redirected_to page_path(copy)
    assert_equal "Jobs Copy", copy.title
    assert_equal 0, copy.live_rows.count

    post page_duplicate_path(@jobs.table), as: :json, params: { name: "Jobs With Rows", include_rows: true }
    assert_response :created
    with_rows = Page.find(response.parsed_body.dig("table", "id"))
    assert_equal 2, with_rows.live_rows.count
  end

  test "a viewer gets 404 when trying to duplicate a table" do
    sign_in_as members(:viewer)
    assert_no_difference -> { Page.where(kind: "table").count } do
      post page_duplicate_path(@jobs.table), params: { name: "Nope" }
    end
    assert_response :not_found
  end
end

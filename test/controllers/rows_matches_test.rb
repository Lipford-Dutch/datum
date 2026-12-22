require "test_helper"

# #101: Find asks where its matches are, and the rows stay as they are.
class RowsMatchesTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @view = @jobs.table.default_view
  end

  def matches(**params)
    get matches_page_rows_path(@jobs.table, format: :json), params: { view: @view.id, **params }
    response.parsed_body
  end

  test "the matches of a term in the view, as places, row ids and field keys" do
    sign_in_as members(:viewer)
    assert_equal({ "total" => 2, "more" => false, "matches" => [
      { "place" => 0, "row" => @jobs.roof.id, "field" => @jobs.status.key },
      { "place" => 1, "row" => @jobs.fence.id, "field" => @jobs.name.key }
    ] }, matches(q: "en"))
    assert_response :success
    assert_equal({ "total" => 0, "more" => false, "matches" => [] }, matches(q: "zzz"))
  end

  test "only the fields on screen are searched, the view's own when none are sent" do
    Views::Edit.new(members(:owner), @jobs.table).update(@view, "hidden_fields" => [ @jobs.status.key ])
    sign_in_as members(:viewer)
    assert_equal [ @jobs.name.key ], matches(q: "en")["matches"].map { it["field"] }
    assert_equal [ @jobs.status.key ], matches(q: "en", fields: [ @jobs.status.key ].to_json)["matches"].map { it["field"] }
  end

  test "places follow the member's private filter and sort" do
    sign_in_as members(:viewer)
    sorts = [ { field: @jobs.price.key, direction: "asc" } ].to_json
    assert_equal [ [ 0, @jobs.fence.id ], [ 1, @jobs.roof.id ] ], matches(q: "f", fields: [ @jobs.name.key ].to_json, sorts: sorts)["matches"].map { it.values_at("place", "row") }
    filters = [ { field: @jobs.status.key, op: "is", value: @jobs.done } ].to_json
    assert_equal [ @jobs.fence.id ], matches(q: "e", fields: [ @jobs.name.key ].to_json, filters: filters)["matches"].map { it["row"] }
    matches(q: "e", filters: [ { field: "nope", op: "is", value: 1 } ].to_json)
    assert_response :unprocessable_entity
  end

  test "a member who may not see the table gets 404" do
    Sharing.new(members(:owner), @jobs.table).restrict
    sign_in_as members(:viewer)
    get matches_page_rows_path(@jobs.table, format: :json), params: { view: @view.id, q: "roof" }
    assert_response :not_found
  end

  test "the rows request takes no find term: rows, total and summaries stay" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id, q: "enc" }
    assert_response :ok
    assert_equal %w[Roof Fence], response.parsed_body["rows"].map { it["title"] }
    assert_equal 2, response.parsed_body["total"]
  end
end

require "test_helper"

class Pages::BulkActionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @view = @jobs.table.default_view
    @twice = add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
  end

  test "editor bulk-edits selected rows via view ranges and respects private filter overrides" do
    sign_in_as members(:editor)
    post page_bulk_action_path(@jobs.table), params: {
      operation: "edit",
      view: @view.id,
      ranges: [ [ 0, 1, @jobs.roof.id, @jobs.fence.id ] ],
      field: @jobs.status.key,
      value: @jobs.done
    }, as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal 2, body["rows"]
    assert_equal 1, body["updated"] # fence was already Done
    assert_equal @jobs.done, @jobs.roof.reload.values[@jobs.status.key]
    assert_equal @jobs.done, @jobs.fence.reload.values[@jobs.status.key]
  end

  test "editor can clear a field across selected rows" do
    sign_in_as members(:editor)
    post page_bulk_action_path(@jobs.table), params: {
      operation: "edit",
      row_ids: [ @jobs.roof.id, @jobs.fence.id ],
      field: @jobs.price.key,
      clear: true
    }, as: :json

    assert_response :success
    assert_equal 2, response.parsed_body["updated"]
    assert_nil @jobs.roof.reload.values[@jobs.price.key]
    assert_nil @jobs.fence.reload.values[@jobs.price.key]
  end

  test "editor can bulk-trash and bulk-restore selected rows" do
    sign_in_as members(:editor)
    post page_bulk_action_path(@jobs.table), params: {
      operation: "trash",
      view: @view.id,
      ranges: [ [ 0, 1, @jobs.roof.id, @jobs.fence.id ] ]
    }, as: :json

    assert_response :success
    ids = response.parsed_body["ids"]
    assert_equal 2, response.parsed_body["trashed"]
    assert @jobs.roof.reload.trashed?
    assert @jobs.fence.reload.trashed?

    post page_bulk_action_path(@jobs.table), params: {
      operation: "restore",
      row_ids: ids
    }, as: :json

    assert_response :success
    assert_equal 2, response.parsed_body["restored"]
    assert_not @jobs.roof.reload.trashed?
    assert_not @jobs.fence.reload.trashed?
  end

  test "viewer is refused bulk actions with 404 and cannot mutate rows" do
    sign_in_as members(:viewer)
    %w[edit trash restore].each do |op|
      post page_bulk_action_path(@jobs.table), params: {
        operation: op,
        row_ids: [ @jobs.roof.id ],
        field: @jobs.price.key,
        value: "1"
      }, as: :json
      assert_response :not_found
    end
    assert_equal 1200, @jobs.roof.reload.values[@jobs.price.key]
    assert_not @jobs.roof.trashed?
  end

  test "invalid operation, system field, and invalid value return 422 with errors" do
    sign_in_as members(:editor)

    post page_bulk_action_path(@jobs.table), params: { operation: "bogus" }, as: :json
    assert_response :unprocessable_entity
    assert_not_empty response.parsed_body["errors"]

    post page_bulk_action_path(@jobs.table), params: {
      operation: "edit",
      row_ids: [ @jobs.roof.id ],
      field: @twice.key,
      value: "10"
    }, as: :json
    assert_response :unprocessable_entity

    post page_bulk_action_path(@jobs.table), params: {
      operation: "edit",
      row_ids: [ @jobs.roof.id ],
      field: @jobs.price.key,
      value: "nope"
    }, as: :json
    assert_response :unprocessable_entity
    assert_equal 1200, @jobs.roof.reload.values[@jobs.price.key]
  end

  test "rows JSON includes summaries and supports summaries_only for viewers and editors" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id }
    assert_response :success
    summaries = response.parsed_body["summaries"]
    assert_equal({ "fn" => "count", "value" => 2 }, summaries[@jobs.name.key])
    assert_equal({ "fn" => "sum", "value" => 1650.5 }, summaries[@jobs.price.key])

    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id, summaries_only: 1 }
    assert_response :success
    assert_nil response.parsed_body["rows"]
    assert_equal 1650.5, response.parsed_body.dig("summaries", @jobs.price.key, "value")
  end
end

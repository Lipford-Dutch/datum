require "test_helper"

# #102: a member's private state of a view (filters, sorts, group, hidden
# fields, field order, summaries) is sent with each read and used by every
# read of that view for them: the rows, the summaries, Find's matches, a
# selection sent as places, and CSV export. It is checked as the saved view's
# settings are, and the view itself never changes.
class PrivateViewStateTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @gate = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "80", @jobs.status.key => "Open" }).row
    @view = @jobs.table.default_view
    @before = @view.reload.settings
  end

  test "a private group and summaries group and total the rows, for a viewer too, and the view is unchanged" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json), params: {
      view: @view.id, group_by: { field: @jobs.status.key, direction: "asc" }.to_json,
      summaries: { @jobs.price.key => "max" }.to_json
    }
    assert_response :ok
    assert_equal [ 2, 1 ], response.parsed_body["groups"].map { it["count"] }
    assert_equal({ "fn" => "max", "value" => 1200.0 }, response.parsed_body.dig("summaries", @jobs.price.key).slice("fn", "value").transform_values { it.is_a?(Numeric) ? it.to_f : it })
    assert_equal %w[Roof Gate Fence], response.parsed_body["rows"].map { it["title"] }

    # null: not grouped privately, though the saved view is.
    Views::Edit.new(members(:owner), @jobs.table).update(@view, "group_by" => { "field" => @jobs.status.key, "direction" => "asc" })
    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id, group_by: "null" }
    assert_response :ok
    assert_nil response.parsed_body["groups"]
    assert_equal @before.merge("group_by" => { "field" => @jobs.status.key, "direction" => "asc" }), @view.reload.settings
  end

  test "a private state is checked as a saved one is: a group by a field that is not there is refused" do
    sign_in_as members(:editor)
    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id, group_by: { field: "gone", direction: "asc" }.to_json }
    assert_response :unprocessable_entity
    assert_predicate response.parsed_body["errors"], :any?
    get page_rows_path(@jobs.table, format: :json), params: { view: @view.id, group_by: "{bad" }
    assert_response :unprocessable_entity
    assert_equal @before, @view.reload.settings
  end

  test "Find's matches follow the private hidden fields when no fields are sent" do
    sign_in_as members(:viewer)
    # "o" is in Roof, and in Open and Done, which this member hid.
    get matches_page_rows_path(@jobs.table, format: :json), params: { view: @view.id, q: "o", hidden_fields: [ @jobs.status.key ].to_json }
    assert_response :ok
    assert_equal [ [ @jobs.roof.id, @jobs.name.key ] ], response.parsed_body["matches"].map { it.values_at("row", "field") }
  end

  test "a selection sent as places is counted in the private group's order" do
    sign_in_as members(:editor)
    # Grouped by Status: Open (Roof, Gate), then Done (Fence). Place 1 is Gate.
    post page_clear_path(@jobs.table), as: :json, params: {
      view: @view.id, ranges: [ [ 1, 1, @gate.id, @gate.id ] ], fields: [ @jobs.price.key ],
      group_by: { field: @jobs.status.key, direction: "asc" }
    }
    assert_response :ok
    assert_nil @gate.reload.value(@jobs.price)
    assert_equal [ 1200, 450.5 ], [ @jobs.roof, @jobs.fence ].map { it.reload.value(@jobs.price) }
  end

  test "CSV export follows the private filters, sorts, group, hidden fields and order" do
    sign_in_as members(:viewer)
    get page_view_export_path(@jobs.table, @view), params: {
      filters: [ { field: @jobs.status.key, op: "is", value: @jobs.open } ].to_json,
      sorts: [ { field: @jobs.price.key, direction: "asc" } ].to_json,
      hidden_fields: [ @jobs.price.key ].to_json
    }
    assert_response :success
    assert_equal "\uFEFFName,Status\nGate,Open\nRoof,Open\n", response.body.force_encoding("UTF-8")

    get page_view_export_path(@jobs.table, @view), params: { field_order: [ @jobs.status.key, @jobs.price.key ].to_json }
    assert_equal "Name,Status,Price", response.body.force_encoding("UTF-8").delete_prefix("\uFEFF").lines.first.chomp
    assert_equal @before, @view.reload.settings
  end

  test "a private state never shows a field the member may not use" do
    shop = create_shop
    Sharing.new(members(:owner), shop.customers).restrict
    sign_in_as members(:editor)
    phone = shop.key("Customer phone")
    get page_rows_path(shop.jobs, format: :json), params: { view: shop.jobs.default_view.id, filters: [ { field: phone, op: "is_not_empty" } ].to_json }
    assert_response :unprocessable_entity
    assert_equal [ "You cannot filter by Customer phone: it shows data you do not have access to." ], response.parsed_body["errors"]

    get page_view_export_path(shop.jobs, shop.jobs.default_view), params: { filters: [ { field: phone, op: "is_not_empty" } ].to_json }
    assert_response :unprocessable_entity
  end
end

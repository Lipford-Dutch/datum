require "test_helper"

# Views over HTTP: each has its own URL and keeps its own settings, rows read
# back through a view use its filters, sorts and grouping, and only editors
# change views.
class ViewsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ActionCable::TestHelper
  setup do
    @jobs = create_jobs_table
    @first = @jobs.table.views.sole
  end

  test "a view made with a filter and a sort reads its rows back that way, and its settings survive a reload" do
    sign_in_as members(:editor)
    post page_views_path(@jobs.table), as: :json, params: { view: {
      name: "Cheap first", filters: [ { field: @jobs.price.key, op: "<", value: "2000" } ], sorts: [ { field: @jobs.price.key, direction: "asc" } ],
      group_by: { field: @jobs.status.key, direction: "desc" }, hidden_fields: [ @jobs.status.key ],
      field_order: [ @jobs.status.key, @jobs.price.key ], field_widths: { @jobs.price.key => 150 }, frozen_fields: 2
    } }
    assert_response :created
    view = @jobs.table.views.find(response.parsed_body.dig("view", "id"))

    get page_rows_path(@jobs.table, format: :json), params: { view: view.id }
    assert_equal %w[Fence Roof], response.parsed_body["rows"].map { it["title"] }
    assert_equal [ [ @jobs.done, 1 ], [ @jobs.open, 1 ] ], response.parsed_body["groups"].map { it.values_at("value", "count") }

    get page_view_path(@jobs.table, view, format: :json)
    saved = response.parsed_body["view"]
    assert_equal [ "Cheap first", [ @jobs.status.key ], [ @jobs.status.key, @jobs.price.key ], { @jobs.price.key => 150 }, 2 ],
      saved.values_at("name", "hidden_fields", "field_order", "field_widths", "frozen_fields")
    assert_equal [ "Name", "Price", "Status" ], response.parsed_body["fields"].map { it["name"] }

    get page_view_path(@jobs.table, @first, format: :json)
    assert_equal [ [], [], nil, [] ], response.parsed_body["view"].values_at("filters", "sorts", "group_by", "hidden_fields")
    get page_rows_path(@jobs.table, format: :json), params: { view: @first.id }
    assert_equal %w[Roof Fence], response.parsed_body["rows"].map { it["title"] }
  end

  test "a filter with an operator its field does not declare is refused when saved" do
    sign_in_as members(:editor)
    patch page_view_path(@jobs.table, @first), as: :json, params: { view: { filters: [ { field: @jobs.price.key, op: "contains", value: "1" } ] } }
    assert_response :unprocessable_entity
    assert_equal [ "Price cannot be filtered with \"contains\". It takes: =, !=, <, <=, >, >=, is_empty, is_not_empty." ], response.parsed_body["errors"]
    assert_equal [], @first.reload.filters
  end

  test "each view has its own page; tabs link them; forms rename, duplicate, move and delete" do
    second = @jobs.table.views.create!(name: "Second", position: 1)
    sign_in_as members(:editor)
    get page_view_path(@jobs.table, second)
    assert_response :success
    assert_select ".view-tabs a[aria-current=page]", "Second"
    assert_select "[data-grid-view-value*='\"name\":\"Second\"']"

    patch page_view_path(@jobs.table, second), params: { view: { name: "Open jobs" } }
    assert_redirected_to page_view_path(@jobs.table, second)
    post page_view_duplicate_path(@jobs.table, second)
    copy = @jobs.table.views.reload.last
    assert_redirected_to page_view_path(@jobs.table, copy)
    patch page_view_move_path(@jobs.table, copy), params: { direction: "left" }
    patch page_view_move_path(@jobs.table, copy), params: { direction: "left" }
    assert_equal [ "Copy of Open jobs", "All rows", "Open jobs" ], @jobs.table.views.reload.map(&:name)
    delete page_view_path(@jobs.table, copy)
    delete page_view_path(@jobs.table, second)
    delete page_view_path(@jobs.table, @first)
    assert_equal "A table always keeps one view, so its last view cannot be deleted.", flash[:alert]
    assert_equal [ "All rows" ], @jobs.table.views.reload.map(&:name)
  end

  test "a viewer reads views and their rows; every view and cell write answers 404 and changes nothing" do
    sign_in_as members(:viewer)
    get page_view_path(@jobs.table, @first)
    assert_response :success
    get page_rows_path(@jobs.table, format: :json), params: { view: @first.id }
    assert_response :success

    post page_views_path(@jobs.table), as: :json, params: { view: { name: "Mine" } }
    assert_response :not_found
    patch page_view_path(@jobs.table, @first), as: :json, params: { view: { name: "Mine" } }
    assert_response :not_found
    post page_view_duplicate_path(@jobs.table, @first)
    assert_response :not_found
    patch page_view_move_path(@jobs.table, @first), params: { direction: "right" }
    assert_response :not_found
    delete page_view_path(@jobs.table, @first)
    assert_response :not_found
    patch page_cells_path(@jobs.table), as: :json, params: { rows: [ { id: @jobs.roof.id, values: { @jobs.price.key => "1" } } ] }
    assert_response :not_found
    assert_equal [ [ "All rows" ], 1200 ], [ @jobs.table.views.map(&:name), @jobs.roof.reload.values[@jobs.price.key] ]
  end

  test "the batch endpoint pastes cells, reports each refusal, and adds rows" do
    sign_in_as members(:editor)
    patch page_cells_path(@jobs.table), as: :json, params: {
      rows: [ { id: @jobs.roof.id, values: { @jobs.price.key => "15", @jobs.status.key => "Nope" } } ],
      add: [ { values: { @jobs.name.key => "Shed", @jobs.price.key => "2" } } ]
    }
    assert_response :success
    body = response.parsed_body
    assert_equal 3, body["saved"]
    assert_equal [ { "row" => @jobs.roof.id, "field" => @jobs.status.key, "message" => "Status has no choice called Nope." } ], body["refused"]
    assert_equal 15, body["rows"].sole.dig("values", @jobs.price.key)
    assert_equal "Shed", body["added"].sole["title"]

    patch page_cells_path(@jobs.table), as: :json, params: { rows: "everything" }
    assert_response :unprocessable_entity
  end

  test "rows.json groups on request and refuses a view of another table" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json), params: { group_by: { field: @jobs.status.key }.to_json }
    assert_equal [ 1, 1 ], response.parsed_body["groups"].map { it["count"] }

    other = create_jobs_table(parent: pages(:handbook))
    get page_rows_path(@jobs.table, format: :json), params: { view: other.table.views.sole.id }
    assert_response :not_found
  end

  test "a restricted table: views, grouped rows and cells answer 404 to a member not shared on it; an edit share does not let a viewer edit" do
    jobs = create_jobs_table(parent: pages(:projects))
    view = jobs.table.views.sole
    sharing = Sharing.new(members(:owner), pages(:projects))
    sharing.restrict
    sharing.add(members(:viewer), "edit")

    sign_in_as members(:editor)
    get page_view_path(jobs.table, view)
    assert_response :not_found
    get page_view_path(jobs.table, view, format: :json)
    assert_response :not_found
    get page_rows_path(jobs.table, format: :json), params: { view: view.id, group_by: { field: jobs.status.key }.to_json }
    assert_response :not_found
    post page_views_path(jobs.table), as: :json, params: { view: { name: "Mine" } }
    assert_response :not_found
    patch page_cells_path(jobs.table), as: :json, params: { rows: [ { id: jobs.roof.id, values: { jobs.price.key => "1" } } ] }
    assert_response :not_found

    sign_in_as members(:viewer)
    get page_rows_path(jobs.table, format: :json), params: { view: view.id }
    assert_response :success, "a viewer with a share reads the rows"
    patch page_view_path(jobs.table, view), as: :json, params: { view: { name: "Mine" } }
    assert_response :not_found
    post page_view_duplicate_path(jobs.table, view)
    assert_response :not_found
    patch page_cells_path(jobs.table), as: :json, params: { rows: [ { id: jobs.roof.id, values: { jobs.price.key => "1" } } ] }
    assert_response :not_found
    assert_raises(Access::Denied) { Rows::Batch.new(members(:viewer), jobs.table).call(rows: []) }
    assert_raises(Access::Denied) { Views::Edit.new(members(:viewer), jobs.table).update(view, "name" => "Mine") }
    assert_equal [ "All rows", 1200 ], [ view.reload.name, jobs.roof.reload.values[jobs.price.key] ]
  end

  test "a selection is cleared by the view's order and the selected places; a large one in a job that reports progress" do
    sign_in_as members(:editor)
    view = @first
    Views::Edit.new(members(:owner), @jobs.table).update(view, "sorts" => [ { "field" => @jobs.price.key, "direction" => "asc" } ])
    post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ 0, 0 ] ], fields: [ @jobs.price.key ] }
    assert_response :success
    assert_equal({ "cleared" => 1, "rows" => 1 }, response.parsed_body)
    assert_nil @jobs.fence.reload.value(@jobs.price), "the cheapest row, first in the view's order"
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)

    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 600.times.map { { @jobs.price.key => "5" } })
    assert_enqueued_with(job: ClearCellsJob) do
      post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ 0, 700 ] ], fields: [ @jobs.price.key ] }
    end
    assert_response :accepted
    assert_equal 602, response.parsed_body["rows"]
    token = response.parsed_body["job"]
    signals = capture_broadcasts(Rows::Write.stream(@jobs.table)) { perform_enqueued_jobs }
    progress = signals.select { it["event"] == "clearing" && it["job"] == token }
    assert_equal [ 200, 400, 600, 602 ], progress.map { it["done"] }
    assert_equal({ "event" => "cleared", "count" => 601, "job" => token, "by" => members(:editor).id }, signals.find { it["event"] == "cleared" })
    assert_equal 0, @jobs.table.live_rows.where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count

    post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ "a", 1 ] ], fields: [ @jobs.price.key ] }
    assert_response :unprocessable_entity
  end

  test "adding a choice is one choice through its own endpoint; a viewer is refused" do
    sign_in_as members(:editor)
    post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: { name: "Waiting" }
    assert_response :created
    assert_equal "Waiting", response.parsed_body.dig("choice", "name")
    assert_equal %w[Open Done Waiting], response.parsed_body.dig("field", "options", "choices").map { it["name"] }

    sign_in_as members(:viewer)
    post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: { name: "Mine" }
    assert_response :not_found
    assert_equal 3, @jobs.status.reload.value_type.choices.size
  end
end

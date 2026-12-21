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
    assert_equal({ @jobs.price.key => [ 1200, 15 ] }, body["undo"].fetch(@jobs.roof.id.to_s))
    shed = body["added"].sole["id"]
    assert_equal [ shed ], body["undo"]["added"], "undo trashes the added row rather than blanking it"

    patch page_cells_path(@jobs.table), as: :json, params: { rows: [
      { id: @jobs.roof.id, values: { @jobs.price.key => 1200 }, expected: { @jobs.price.key => 15 } },
      { id: shed, values: {}, expected: {}, trash: true }
    ] }
    assert_response :success
    assert Page.find(shed).trashed?
    assert_equal 1200, @jobs.roof.reload.values[@jobs.price.key]

    patch page_cells_path(@jobs.table), as: :json, params: { rows: "everything" }
    assert_response :unprocessable_entity
  end

  test "a stale expected value rolls back the whole batch" do
    sign_in_as members(:editor)
    key = @jobs.price.key
    assert_no_difference "Change.count" do
      patch page_cells_path(@jobs.table), as: :json, params: { rows: [
        { id: @jobs.roof.id, values: { key => 10 }, expected: { key => 1200 } },
        { id: @jobs.fence.id, values: { key => 20 }, expected: { key => 400 } }
      ] }
    end
    assert_response :conflict
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)
    assert_equal 450.5, @jobs.fence.reload.value(@jobs.price)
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

  test "a selection is cleared by the view's order and the selected places; a large one in a task that reports progress" do
    sign_in_as members(:editor)
    view = @first
    Views::Edit.new(members(:owner), @jobs.table).update(view, "sorts" => [ { "field" => @jobs.price.key, "direction" => "asc" } ])
    post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ], fields: [ @jobs.price.key ] }
    assert_response :success
    undo = { @jobs.fence.id.to_s => { @jobs.price.key => [ 450.5, nil ] } }
    assert_equal({ "cleared" => 1, "rows" => 1, "refused" => [], "undo" => undo }, response.parsed_body)
    assert_nil @jobs.fence.reload.value(@jobs.price), "the cheapest row, first in the view's order"
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)

    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 600.times.map { { @jobs.price.key => "5" } })
    places = Rows::Query.new(@jobs.table, member: members(:editor), sorts: view.reload.sorts).ids([ [ 0, 601 ] ])
    assert_enqueued_with(job: BulkTaskJob) do
      post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ 0, 601, places.first, places.last ] ], fields: [ @jobs.price.key ] }
    end
    assert_response :accepted
    task = BulkTask.find(response.parsed_body.dig("task", "id"))
    assert_equal [ "queued", 602, 0 ], [ task.state, task.total, task.done ]

    # Rows added to the view after the member confirmed are not cleared.
    late = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.price.key => "1" }).row
    signals = capture_broadcasts(Rows::Write.stream(@jobs.table)) { perform_enqueued_jobs }
    progress = signals.select { it["event"] == "task" }.map { it["task"].values_at("state", "done") }
    assert_equal [ [ "running", 0 ], [ "running", 200 ], [ "running", 400 ], [ "running", 600 ], [ "running", 602 ], [ "done", 602 ] ], progress
    assert_equal [ "done", 601 ], task.reload.then { [ it.state, it.count ] }
    assert_equal 0, @jobs.table.live_rows.where.not(id: late.id).where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count
    assert_equal 1, late.reload.value(@jobs.price)

    get page_task_path(@jobs.table, task, format: :json)
    assert_equal [ "done", 602, 601 ], response.parsed_body["task"].values_at("state", "done", "count")

    post page_clear_path(@jobs.table), as: :json, params: { view: view.id, ranges: [ [ "a", 1, places.first, places.last ] ], fields: [ @jobs.price.key ] }
    assert_response :unprocessable_entity
  end

  test "a task that keeps failing stops and says how far it got; asked to, it does the rest of the same rows" do
    ids = Rows::Write.new(members(:owner)).create_rows(@jobs.table, 450.times.map { { @jobs.price.key => "5" } }).map { it.row.id }
    task = BulkTask.start(kind: "clear", table: @jobs.table, member: members(:editor), items: ids, options: { "keys" => [ @jobs.price.key ] })
    calls = 0
    failing = Module.new do
      define_method(:call) { |chunk| (calls += 1) > 1 ? raise("disk full") : super(chunk) }
    end
    Rows::Clear.prepend(failing)
    work_off_jobs

    task.reload
    assert_equal [ "stopped", 200, 200 ], [ task.state, task.done, task.count ]
    assert_equal "Clearing stopped after 200 of 450 rows. The rest were not changed.", task.message
    assert_equal 250, Page.where(id: ids).where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count

    failing.send(:remove_method, :call)
    sign_in_as members(:editor)
    post page_task_resumption_path(@jobs.table, task), as: :json
    assert_response :accepted
    perform_enqueued_jobs
    assert_equal [ "done", 450, 450 ], task.reload.then { [ it.state, it.done, it.count ] }
    assert_equal 0, Page.where(id: ids).where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count
  ensure
    failing.send(:remove_method, :call) if failing&.method_defined?(:call)
  end

  test "a task lost with its process is started again from where it was when it is asked for; a viewer cannot make it go on" do
    ids = Rows::Write.new(members(:owner)).create_rows(@jobs.table, 300.times.map { { @jobs.price.key => "5" } }).map { it.row.id }
    task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:editor), items: ids, options: { "keys" => [ @jobs.price.key ] },
      total: 300, done: 200, state: "running", updated_at: 2.minutes.ago)

    sign_in_as members(:viewer)
    post page_task_resumption_path(@jobs.table, task), as: :json
    assert_response :not_found
    assert_enqueued_with(job: BulkTaskJob) { get page_task_path(@jobs.table, task, format: :json) }
    assert_equal "queued", response.parsed_body.dig("task", "state")
    perform_enqueued_jobs
    assert_equal [ "done", 300, 100 ], task.reload.then { [ it.state, it.done, it.count ] }, "only the 100 it had not reached"
  end

  test "a task stops at once, saying why, when its member may no longer change the table" do
    ids = Rows::Write.new(members(:owner)).create_rows(@jobs.table, 300.times.map { { @jobs.price.key => "5" } }).map { it.row.id }
    task = BulkTask.start(kind: "clear", table: @jobs.table, member: members(:editor), items: ids, options: { "keys" => [ @jobs.price.key ] })
    members(:editor).update!(role: "viewer")
    perform_enqueued_jobs
    assert_equal "Clearing stopped after 0 of 300 rows because you can no longer change this table. The rest were not changed.", task.reload.message
  end

  test "adding a choice is one choice through its own endpoint; a viewer is refused" do
    sign_in_as members(:editor)
    post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: { name: "Waiting" }
    assert_response :created
    assert_equal "Waiting", response.parsed_body.dig("choice", "name")
    assert_equal %w[Open Done Waiting], response.parsed_body.dig("field", "options", "choices").map { it["name"] }

    [ "", "   ", nil, [ "Waiting" ], { name: "x" } ].each do |name|
      post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: { name: name }.compact
      assert_response :unprocessable_entity, name.inspect
      assert_equal [ "A choice needs a name." ], response.parsed_body["errors"]
    end
    post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: {}
    assert_response :unprocessable_entity

    sign_in_as members(:viewer)
    post page_field_choices_path(@jobs.table, @jobs.status), as: :json, params: { name: "Mine" }
    assert_response :not_found
    assert_equal 3, @jobs.status.reload.value_type.choices.size
  end

  test "row_height saves for editors and is refused for viewers" do
    sign_in_as members(:editor)
    patch page_view_path(@jobs.table, @first), as: :json, params: { view: { row_height: "medium" } }
    assert_response :ok
    assert_equal "medium", response.parsed_body.dig("view", "row_height")
    assert_equal "medium", @first.reload.row_height

    sign_in_as members(:viewer)
    patch page_view_path(@jobs.table, @first), as: :json, params: { view: { row_height: "tall" } }
    assert_response :not_found
    assert_equal "medium", @first.reload.row_height
  end

  private
    # Every job queued, and every retry they queue, until none is left.
    def work_off_jobs
      10.times { enqueued_jobs.empty? ? break : perform_enqueued_jobs }
    end
end

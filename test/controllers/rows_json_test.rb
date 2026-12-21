require "test_helper"

# The JSON the grid will use (M5): session-authenticated, CSRF protected,
# through the access check. Problems are 422 with sentences; no access is 404.
class RowsJsonTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
  end

  test "an editor reads a block of rows, sorted and filtered, with the total" do
    sign_in_as members(:editor)
    get page_rows_path(@jobs.table, format: :json), params: {
      filters: [ { field: @jobs.status.key, op: "is_any_of", value: %w[Open Done] } ].to_json,
      sorts: [ { field: @jobs.price.key, direction: "asc" } ].to_json, offset: 0, limit: 1
    }

    assert_response :success
    assert_equal 2, response.parsed_body["total"]
    assert_equal [ [ @jobs.name.key, "Name", "text", true ], [ @jobs.price.key, "Price", "currency", false ] ],
      response.parsed_body["fields"].first(2).map { it.values_at("key", "name", "type", "primary") }
    row = response.parsed_body["rows"].sole
    assert_equal [ @jobs.fence.id, "Fence" ], [ row["id"], row["title"] ]
    assert_equal({ @jobs.name.key => "Fence", @jobs.price.key => 450.5, @jobs.status.key => @jobs.done }, row["values"])
  end

  test "a bad filter, sort or limit is 422 with sentences" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json), params: { filters: [ { field: "nope", op: "is", value: 1 } ].to_json, limit: 501 }
    assert_response :unprocessable_entity
    assert_equal [ "The limit must be a whole number from 1 to 500.", "This table has no field \"nope\"." ], response.parsed_body["errors"]

    get page_rows_path(@jobs.table, format: :json), params: { sorts: "{not json" }
    assert_response :unprocessable_entity
    assert_equal [ "Sorts must be JSON: a list of objects." ], response.parsed_body["errors"]
  end

  test "an editor adds a row, writes cells, moves and trashes it" do
    sign_in_as members(:editor)
    post page_rows_path(@jobs.table), params: { values: { @jobs.name.key => "Gate", @jobs.price.key => 80 } }, as: :json
    assert_response :created
    gate = Page.find(response.parsed_body.dig("row", "id"))
    assert_equal "Gate", gate.title

    patch page_values_path(gate), params: { values: { @jobs.price.key => "95.5", @jobs.status.key => "Open" } }, as: :json
    assert_response :success
    assert_equal({ @jobs.price.key => 95.5, @jobs.status.key => @jobs.open }, response.parsed_body["changed"])
    assert_equal 95.5, response.parsed_body.dig("row", "values", @jobs.price.key)

    patch page_move_path(gate), params: { before_id: @jobs.roof.id }, as: :json
    assert_response :no_content
    assert_equal %w[Gate Roof Fence], @jobs.table.live_rows.ordered.map(&:title)

    delete page_path(gate), as: :json
    assert_response :no_content
    assert gate.reload.trashed?
  end

  test "a bad value is 422 with a sentence naming the field" do
    sign_in_as members(:editor)
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "a lot" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." ], response.parsed_body["errors"]

    post page_rows_path(@jobs.table), params: { values: { @jobs.status.key => "Maybe" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Status has no choice called Maybe." ], response.parsed_body["errors"]
  end

  test "a write from a stale read of the same field is 409" do
    sign_in_as members(:editor)
    seen = @jobs.roof.values
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "5" })

    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "7" }, expected: seen }, as: :json
    assert_response :conflict
    assert_match "Someone else changed Price", response.parsed_body["errors"].sole
  end

  test "a viewer's writes are refused with 404 and change nothing" do
    sign_in_as members(:viewer)
    get page_rows_path(@jobs.table, format: :json)
    assert_response :success

    post page_rows_path(@jobs.table), params: { values: { @jobs.name.key => "Mine" } }, as: :json
    assert_response :not_found
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }, as: :json
    assert_response :not_found
    patch page_move_path(@jobs.fence), params: { before_id: @jobs.roof.id }, as: :json
    assert_response :not_found
    delete page_path(@jobs.roof), as: :json
    assert_response :not_found

    assert_equal 2, @jobs.table.live_rows.count
    assert_equal 1200, Page.find(@jobs.roof.id).values[@jobs.price.key]
  end

  test "a table or row the member may not see is 404, and a page that is not a table is 404" do
    sign_in_as members(:editor)
    @jobs.table.trash
    get page_rows_path(@jobs.table, format: :json)
    assert_response :not_found
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }, as: :json
    assert_response :not_found

    get page_rows_path(pages(:handbook), format: :json)
    assert_response :not_found
  end

  test "a body of the wrong shape is 422 with a sentence, never an error" do
    sign_in_as members(:editor)
    field = page_field_path(@jobs.table, @jobs.status)
    [
      [ :patch, page_values_path(@jobs.roof), { values: "f2" }, "Values must be an object of field keys and values." ],
      [ :patch, page_values_path(@jobs.roof), { values: [ 1 ] }, "Values must be an object of field keys and values." ],
      [ :patch, page_values_path(@jobs.roof), { values: {}, expected: [ 1 ] }, "Expected values must be an object of field keys and values." ],
      [ :patch, page_values_path(@jobs.roof), { values: {}, expected: "{not json" }, "Expected values must be an object of field keys and values." ],
      [ :post, page_rows_path(@jobs.table), { values: "f2" }, "Values must be an object of field keys and values." ],
      [ :post, page_fields_path(@jobs.table), { field: "x" }, "A field is an object with a name, a type and options." ],
      [ :post, page_fields_path(@jobs.table), { field: { name: "Qty", type: "number", options: [ 1 ] } }, "The options of Qty must be an object of names and values." ],
      [ :patch, field, { field: { choices: [ 1 ] } }, "Each choice is a name, or an id and a name." ],
      [ :patch, page_field_retype_path(@jobs.table, @jobs.price), { type: "number", options: [ 1 ] }, "The options of Price must be an object of names and values." ]
    ].each do |verb, path, body, sentence|
      send(verb, path, params: body, as: :json)
      assert_response :unprocessable_entity, "#{verb} #{path} #{body.inspect}"
      assert_equal [ sentence ], response.parsed_body["errors"], body.inspect
    end

    get page_rows_path(@jobs.table, format: :json), params: { offset: "99999999999999999999" }
    assert_response :unprocessable_entity
    assert_equal [ "The offset must be a whole number from 0 to #{Rows::Query::MAXIMUM_OFFSET}." ], response.parsed_body["errors"]
  end

  test "signed out, JSON gets 401" do
    get page_rows_path(@jobs.table, format: :json)
    assert_response :unauthorized
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }, as: :json
    assert_response :unauthorized
  end

  test "a write without the session's CSRF token is refused" do
    sign_in_as members(:editor)
    ActionController::Base.allow_forgery_protection = true
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal 1200, Page.find(@jobs.roof.id).values[@jobs.price.key]
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "private filters and sorts override a view's saved query without changing the view, for viewers too" do
    view = @jobs.table.default_view
    view.update!(filters: [ { field: @jobs.status.key, op: "is", value: @jobs.open } ])
    sign_in_as members(:viewer)

    # Default view filter returns only Roof.
    get page_rows_path(@jobs.table, format: :json), params: { view: view.id }
    assert_response :ok
    assert_equal %w[Roof], response.parsed_body["rows"].map { it["title"] }

    # Private empty filters override shows both rows; private sort reverses order.
    get page_rows_path(@jobs.table, format: :json), params: {
      view: view.id,
      filters: "[]",
      sorts: [ { field: @jobs.price.key, direction: "asc" } ].to_json
    }
    assert_response :ok
    assert_equal %w[Fence Roof], response.parsed_body["rows"].map { it["title"] }
    assert_equal [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ], view.reload.filters

    # Bad JSON is refused with 422.
    get page_rows_path(@jobs.table, format: :json), params: { view: view.id, filters: "{bad" }
    assert_response :unprocessable_entity
  end

  test "clearing a selection with private filters clears only the privately filtered rows" do
    view = @jobs.table.default_view
    sign_in_as members(:editor)

    post page_clear_path(@jobs.table), as: :json, params: {
      view: view.id,
      ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ],
      fields: [ @jobs.price.key ],
      filters: [ { field: @jobs.status.key, op: "is", value: @jobs.done } ]
    }
    assert_response :ok
    assert_equal 1200, Page.find(@jobs.roof.id).value(@jobs.price)
    assert_nil Page.find(@jobs.fence.id).value(@jobs.price)
  end

  test "q filters rows in the table through rows.json" do
    view = @jobs.table.default_view
    sign_in_as members(:viewer)

    get page_rows_path(@jobs.table, format: :json), params: { view: view.id, q: "enc" }
    assert_response :ok
    assert_equal %w[Fence], response.parsed_body["rows"].map { it["title"] }
    assert_equal 1, response.parsed_body["total"]
  end
end

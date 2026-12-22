require "test_helper"

# #94: clearing, bulk editing and trashing act on the rows the person
# selected. Loaded rows go by id; places only for rows the grid has not
# loaded, with the ids it expects at each end, under the view's filters and
# sorts as the grid has them (#101: not a find term, as Find hides no row).
class Pages::SelectionRequestsTest < ActionDispatch::IntegrationTest
  STALE = "These rows have changed. Refresh and select again."

  setup do
    @jobs = create_jobs_table
    writer = Rows::Write.new(members(:owner))
    @shed, @proposal, @deck, @second = [ "Shed", "Write the proposal", "Deck", "Send the proposal" ].map do |name|
      writer.create(@jobs.table, @jobs.name.key => name, @jobs.price.key => "10", @jobs.status.key => "Open").row
    end
    @view = @jobs.table.default_view
    sign_in_as members(:editor)
  end

  test "clearing by row ids clears those rows and no others" do
    post page_clear_path(@jobs.table), as: :json, params: { view: @view.id, row_ids: [ @shed.id, @deck.id ], fields: [ @jobs.price.key ] }

    assert_response :success
    assert_equal [ 2, 2 ], response.parsed_body.values_at("cleared", "rows")
    assert_nil @shed.reload.value(@jobs.price)
    assert_nil @deck.reload.value(@jobs.price)
    assert_equal [ 1200, 450.5, 10, 10 ], [ @jobs.roof, @jobs.fence, @proposal, @second ].map { it.reload.value(@jobs.price) }
  end

  test "places are the view's rows, for trash, bulk edit and clear, and a find term does not move them" do
    # Roof, Fence, Shed, Write the proposal, Deck, Send the proposal.
    post page_clear_path(@jobs.table), as: :json, params: { view: @view.id, q: "proposal", ranges: [ [ 0, 1, @proposal.id, @second.id ] ], fields: [ @jobs.price.key ] }
    assert_response :conflict
    find = { view: @view.id, ranges: [ [ 3, 3, @proposal.id, @proposal.id ], [ 5, 5, @second.id, @second.id ] ] }

    post page_bulk_action_path(@jobs.table), as: :json, params: find.merge(operation: "edit", field: @jobs.price.key, value: "99")
    assert_response :success
    assert_equal 2, response.parsed_body["updated"]
    assert_equal [ 99, 99 ], [ @proposal, @second ].map { it.reload.value(@jobs.price) }

    post page_clear_path(@jobs.table), as: :json, params: find.merge(fields: [ @jobs.price.key ])
    assert_response :success
    assert_equal [ nil, nil ], [ @proposal, @second ].map { it.reload.value(@jobs.price) }

    post page_bulk_action_path(@jobs.table), as: :json, params: find.merge(operation: "trash")
    assert_response :success
    assert_equal 2, response.parsed_body["trashed"]
    assert_equal [ @proposal.id, @second.id ].sort, Page.rows.trashed.where(parent_id: @jobs.table.id).pluck(:id).sort
    assert_equal [ 1200, 450.5 ], [ @jobs.roof, @jobs.fence ].map { it.reload.value(@jobs.price) }
  end

  test "after a row leaves the filter, ids act on the rows on screen and stale places are refused with a sentence" do
    open = [ { field: @jobs.status.key, op: "is", value: @jobs.open } ]
    # On screen: Roof, Shed, Write the proposal, Deck, Send the proposal. Roof is then marked Done and stays on screen.
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => "Done" })

    # The grid selects lines 1 and 2: Shed and Write the proposal, by place.
    stale = { view: @view.id, filters: open, ranges: [ [ 1, 2, @shed.id, @proposal.id ] ] }
    post page_bulk_action_path(@jobs.table), as: :json, params: stale.merge(operation: "trash")
    assert_response :conflict
    assert_equal [ STALE ], response.parsed_body["errors"]
    post page_clear_path(@jobs.table), as: :json, params: stale.merge(fields: [ @jobs.price.key ])
    assert_response :conflict
    assert_equal [ STALE ], response.parsed_body["errors"]
    post page_bulk_action_path(@jobs.table), as: :json, params: stale.merge(operation: "edit", field: @jobs.price.key, value: "1")
    assert_response :conflict
    assert_equal [ 10, 10, 10, 10 ], [ @shed, @proposal, @deck, @second ].map { it.reload.value(@jobs.price) }
    assert_empty Page.rows.trashed.where(parent_id: @jobs.table.id)

    # The same selection by id is exactly those rows.
    by_id = { view: @view.id, filters: open, row_ids: [ @shed.id, @proposal.id ] }
    post page_clear_path(@jobs.table), as: :json, params: by_id.merge(fields: [ @jobs.price.key ])
    assert_response :success
    post page_bulk_action_path(@jobs.table), as: :json, params: by_id.merge(operation: "trash")
    assert_response :success
    assert_equal 2, response.parsed_body["trashed"]
    assert_equal [ @shed.id, @proposal.id ].sort, Page.rows.trashed.where(parent_id: @jobs.table.id).pluck(:id).sort
    assert_equal [ 10, 10 ], [ @deck, @second ].map { it.reload.value(@jobs.price) }
  end

  test "places are refused when the view has more rows than the total the grid read, whatever is at their ends (#125)" do
    # Roof, Fence, Shed, Write the proposal, Deck, Send the proposal: 6 rows.
    run = { view: @view.id, ranges: [ [ 0, 0, @jobs.roof.id, @jobs.roof.id ] ] }
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gate")
    post page_bulk_action_path(@jobs.table), as: :json, params: run.merge(operation: "trash", total: 6)
    assert_response :conflict
    assert_equal [ STALE ], response.parsed_body["errors"]
    assert_empty Page.rows.trashed.where(parent_id: @jobs.table.id)
    post page_bulk_action_path(@jobs.table), as: :json, params: run.merge(operation: "trash", total: 7)
    assert_response :success
  end

  test "places without the ids expected at their ends are refused" do
    post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "trash", view: @view.id, ranges: [ [ 0, 1 ] ] }
    assert_response :conflict
    assert_equal [ STALE ], response.parsed_body["errors"]
    assert_empty Page.rows.trashed.where(parent_id: @jobs.table.id)
  end

  test "bulk edit refuses an empty value unless clear is asked for" do
    [ nil, "", "  ", " \u00a0 ", [], [ "" ], [ nil, " " ], {}, { "a" => "" } ].each do |value|
      post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "edit", row_ids: [ @shed.id ], field: @jobs.price.key, value: value }
      assert_response :unprocessable_entity
      assert_equal [ "Choose a value, or tick Clear value." ], response.parsed_body["errors"]
    end
    assert_equal 10, @shed.reload.value(@jobs.price)

    [ 0, "0" ].each do |value|
      post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "edit", row_ids: [ @shed.id ], field: @jobs.price.key, value: value }
      assert_response :success
      assert_equal 0, @shed.reload.value(@jobs.price)
    end

    paid = add_field(@jobs.table, "Paid", "checkbox")
    Rows::Write.new(members(:owner)).update(@shed, { paid.key => true })
    post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "edit", row_ids: [ @shed.id ], field: paid.key, value: false }
    assert_response :success
    assert_equal 1, response.parsed_body["updated"]
  end

  test "a place past the database's numbers, too many runs and too many row ids are refused with 422, changing nothing" do
    post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "trash", view: @view.id, ranges: [ [ 10**20, 10**20, @shed.id, @shed.id ] ] }
    assert_response :unprocessable_entity
    assert_equal [ "Each range is a first and a last place, as whole numbers from 0 to 10,000,000." ], response.parsed_body["errors"]

    post page_clear_path(@jobs.table), as: :json, params: { view: @view.id, fields: [ @jobs.price.key ],
      ranges: [ [ 0, 0, @jobs.roof.id, @jobs.roof.id ] ] * 1_001 }
    assert_response :unprocessable_entity
    assert_equal [ "Select at most 1,000 separate blocks of rows at a time." ], response.parsed_body["errors"]

    post page_bulk_action_path(@jobs.table), as: :json, params: { operation: "trash", row_ids: [ @shed.id, *(1..100_000).map { -it } ] }
    assert_response :unprocessable_entity
    assert_equal [ "Select at most 100,000 rows at a time." ], response.parsed_body["errors"]
    assert_empty Page.rows.trashed.where(parent_id: @jobs.table.id)
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)
  end
end

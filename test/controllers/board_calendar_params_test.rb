require "test_helper"

# Every parameter of the board's, the calendar's and the workspace's
# endpoints, and every view setting M7 added, sent as a list and as an
# object: each is refused with a sentence (422), never a 500, and nothing
# changes.
class BoardCalendarParamsTest < ActionDispatch::IntegrationTest
  SHAPES = { "a list" => [ "5" ], "an object" => { "a" => "5" } }.freeze

  setup do
    @jobs = create_jobs_table
    @due = add_field(@jobs.table, "Due", "date")
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @board = edit.create("layout" => "board").view
    @calendar = edit.create("layout" => "calendar").view
    sign_in_as members(:owner)
  end

  test "the board's column, offset and limit" do
    good = { column: @jobs.open, offset: "0", limit: "50" }
    each_bad(good) do |params, said|
      get page_view_board_path(@jobs.table, @board, format: :json), params: params
      assert_refused said
    end
  end

  test "the calendar's from, to, offset, limit and undated" do
    good = { from: "2026-11-01", to: "2026-12-01", offset: "0", limit: "50" }
    each_bad(good) do |params, said|
      get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: params
      assert_refused said
    end
    SHAPES.each do |shape, value|
      get page_view_calendar_path(@jobs.table, @calendar, format: :json), params: { undated: "1", offset: value }
      assert_refused "undated with offset as #{shape}"
    end
  end

  test "a drag's values, expected and before_id" do
    good = { values: { @jobs.status.key => @jobs.done }, expected: { @jobs.status.key => @jobs.open }, before_id: @jobs.fence.id.to_s }
    each_bad(good) do |params, said|
      patch page_values_path(@jobs.roof), as: :json, params: params
      assert_includes [ 409, 422 ], response.status, said
      assert response.parsed_body["errors"].all? { it.is_a?(String) && it.end_with?(".") }, said
    end
    assert_equal @jobs.open, @jobs.roof.reload.values[@jobs.status.key]
    patch page_move_path(@jobs.roof), as: :json, params: { before_id: [ @jobs.fence.id ] }
    assert_response :no_content # not a row id: last, as with none
  end

  test "the view settings M7 added, on create and update" do
    settings = %w[layout new_field card_fields hidden_columns collapsed_columns date_field end_date_field
      show_on_cards hide_on_cards hide_columns show_columns collapse_columns expand_columns]
    settings.each do |name|
      SHAPES.each do |shape, value|
        post page_views_path(@jobs.table), as: :json, params: { view: { "layout" => "board", name => value } }
        assert_operator response.status, :<, 500, "create with #{name} as #{shape}"
        assert response.parsed_body["errors"].all? { it.is_a?(String) }, "#{name} as #{shape}" if response.status == 422
        patch page_view_path(@jobs.table, @calendar), as: :json, params: { view: { name => value } }
        assert_operator response.status, :<, 500, "update with #{name} as #{shape}"
      end
    end
    @calendar.reload
    assert_equal [ "calendar", @due.key, nil ], [ @calendar.layout, @calendar.date_field, @calendar.end_date_field ]
  end

  test "the workspace's week start" do
    SHAPES.merge("not a day" => "9").each do |shape, value|
      patch workspace_path, as: :json, params: { workspace: { week_start: value } }
      assert_refused "week_start as #{shape}"
    end
    patch workspace_path, as: :json, params: { workspace: [ "1" ] }
    assert_refused "workspace as a list"
    assert_equal 0, Workspace.current.week_start
  end

  private
    # Each parameter of good replaced, one at a time, by a list and an object.
    def each_bad(good)
      good.each_key do |name|
        SHAPES.each { |shape, value| yield good.merge(name => value), "#{name} as #{shape}" }
      end
    end

    def assert_refused(said)
      assert_response :unprocessable_entity, said
      errors = response.parsed_body["errors"]
      assert errors.present? && errors.all? { it.is_a?(String) && it.end_with?(".") }, "#{said}: #{errors.inspect}"
      assert_equal errors.uniq, errors, "#{said}: a sentence said twice"
    end
end

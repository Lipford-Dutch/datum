require "test_helper"

class TablesDuplicateTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    @jobs = create_jobs_table
    @notes = add_field(@jobs.table, "Notes", "long_text")
    @tax = add_field(@jobs.table, "Total", "formula", { "formula" => "{Price} * 1.1", "format" => "currency", "decimals" => 2 })
    @view = @jobs.table.default_view
    Views::Edit.new(members(:owner), @jobs.table).update(@view,
      "row_height" => "tall",
      "sorts" => [ { "field" => @jobs.price.key, "direction" => "desc" } ],
      "summaries" => { @jobs.price.key => "sum" })
    @board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Intake").view
    Views::Edit.new(members(:owner), @jobs.table).switch_on_form_link(@form)
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @notes.key => "Line one\nLine two" })
  end

  test "duplicates structure and views without rows when include_rows is false" do
    result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Jobs Template", include_rows: false)
    assert result.ok?, result.problems.to_sentence
    copy = result.table

    assert_equal "Jobs Template", copy.title
    assert_equal 0, copy.live_rows.count
    assert_equal @jobs.table.fields.ordered.map { [ it.name, it.type ] }, copy.fields.ordered.map { [ it.name, it.type ] }

    # Select choices preserve ids and colors.
    copy_status = copy.fields.find_by!(name: "Status")
    assert_equal @jobs.status.value_type.choices, copy_status.value_type.choices

    # Formula remaps to the new table's field keys and works on new rows.
    copy_price = copy.fields.find_by!(name: "Price")
    copy_total = copy.fields.find_by!(name: "Total")
    assert_includes copy_total.options["formula"], "{#{copy_price.key}}"
    refute_includes copy_total.options["formula"], "{#{@jobs.price.key}}"
    added = Rows::Write.new(members(:editor)).create(copy, { copy.primary_field.key => "Deck", copy_price.key => "100" })
    assert added.ok?, added.problems.to_sentence
    assert_in_delta 110.0, added.row.reload.value(copy_total), 0.01

    # Views preserve layout, row_height, sorts, summaries, board grouping; never form public token.
    assert_equal [ "All rows", "By status", "Intake" ], copy.views.ordered.map(&:name)
    copy_grid = copy.views.find_by!(name: "All rows")
    assert_equal "tall", copy_grid.row_height
    assert_equal [ { "field" => copy_price.key, "direction" => "desc" } ], copy_grid.sorts
    assert_equal({ copy_price.key => "sum" }, copy_grid.summaries)

    copy_board = copy.views.find_by!(name: "By status")
    assert_equal "board", copy_board.layout
    assert_equal copy_status.key, copy_board.group_by["field"]

    copy_form = copy.views.find_by!(name: "Intake")
    assert_equal "form", copy_form.layout
    refute copy_form.public_link?
    assert_nil copy_form.form_token_digest
  end

  test "duplicates rows when include_rows is true and evaluates formulas on copied rows" do
    result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Jobs Backup", include_rows: true)
    assert result.ok?, result.problems.to_sentence
    perform_enqueued_jobs(only: BulkTaskJob)
    copy = result.table

    assert_equal 2, copy.live_rows.count
    assert_equal %w[Roof Fence], copy.live_rows.ordered.map(&:title)

    copy_roof = copy.live_rows.ordered.first
    copy_price = copy.fields.find_by!(name: "Price")
    copy_status = copy.fields.find_by!(name: "Status")
    copy_notes = copy.fields.find_by!(name: "Notes")
    copy_total = copy.fields.find_by!(name: "Total")

    assert_equal 1200, copy_roof.value(copy_price)
    assert_equal @jobs.open, copy_roof.value(copy_status)
    assert_equal "Line one\nLine two", copy_roof.value(copy_notes)
    assert_in_delta 1320.0, copy_roof.value(copy_total), 0.01

    # Original table rows and IDs are untouched and independent.
    refute_equal @jobs.roof.id, copy_roof.id
  end

  test "does not duplicate webhooks, rules, public links or comments, and keeps the restriction's list" do
    Webhook.create!(created_by: members(:owner), url: "https://example.com/hook", events: [ "row.created" ], table_ids: [ @jobs.table.id ])
    Sharing.new(members(:owner), @jobs.table).restrict
    Sharing.new(members(:owner), @jobs.table).add(members(:editor), "edit")
    Comments::Write.new(members(:owner)).create(@jobs.table, "Hello")

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Clean Copy", include_rows: false)
    assert result.ok?, result.problems.to_sentence
    copy = result.table

    assert_equal [ [ members(:editor).id, "edit" ] ], copy.shares.pluck(:member_id, :level), "the same list, and nothing else"
    assert_equal 0, copy.comments.count
    assert_equal 0, Webhook.where("table_ids LIKE ?", "%#{copy.id}%").count
  end

  test "a viewer cannot duplicate a table" do
    result = Tables::Duplicate.new(members(:viewer), @jobs.table).call(name: "Forbidden", include_rows: false)
    refute result.ok?
    assert_nil result.table
  end
end

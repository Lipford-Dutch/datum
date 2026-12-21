require "test_helper"

# Values that change without a direct edit (#97): a rollup or lookup on a
# linked row, worked out again, is a row.updated in the event feed and to
# webhooks; a shape change that rewrites values is one field event saying
# how many rows changed; and many rows at once are one table event.
class RewrittenRowsEventsTest < ActiveSupport::TestCase
  setup do
    @shop = create_shop
  end

  test "a rollup worked out again on a linked row is a row.updated for that row, and reaches webhooks" do
    hook = Webhook.create!(created_by: members(:owner), url: "https://example.com/hook", events: [ "row.updated" ], table_ids: [ @shop.customers.id ])
    start = Event.maximum(:id)
    write_values(@shop, @shop.deck, { "Price" => "20" })

    events = Event.where("id > ?", start).order(:page_id)
    assert_equal [ [ "row.updated", @shop.acme.id ], [ "row.updated", @shop.deck.id ] ], events.map { [ it.kind, it.page_id ] }
    acme = events.first
    assert_equal({ "fields" => [ @shop.key("Total") ], "recalculated" => true }, acme.payload)
    assert_equal [ @shop.customers.id, members(:owner).id ], [ acme.table_id, acme.member_id ]

    delivery = hook.deliveries.sole
    assert_equal [ "row.updated", @shop.acme.id ], [ delivery.event, delivery.payload.dig("row", "id") ]
    assert_equal({ "name" => "Total", "old" => 150.0, "new" => 180.0 }, delivery.payload.dig("changes", @shop.key("Total")))
  end

  test "a row's own worked-out values are not a second event for it" do
    start = Event.maximum(:id)
    write_values(@shop, @shop.acme, { "Phone" => "555 0111" })
    assert_equal [ @shop.acme.id, @shop.deck.id, @shop.fence.id ], Event.where("id > ?", start).order(:page_id).pluck(:page_id),
      "Acme's edit, then the two jobs whose lookup of its phone changed"
  end

  test "more than EVENT_ROWS rows worked out again at once is one table.recalculated event, and no deliveries" do
    hook = Webhook.create!(created_by: members(:owner), url: "https://example.com/hook", events: [ "row.updated" ])
    jobs = Rows::Write.new(members(:owner)).create_rows(@shop.jobs, Array.new(Rows::Write::Recalc::EVENT_ROWS + 1) { |i|
      { @shop.key("Job name") => "Job #{i}", @shop.key("Customer") => [ @shop.birch.id ] } }).map(&:row)
    hook.deliveries.delete_all
    start = Event.maximum(:id)
    Page.where(id: @shop.birch.id).update_all([ "vals = json_set(vals, ?, '555 0000')", "$.\"#{@shop.key("Phone")}\"" ])

    Rows::Write.new(nil).recalculate(@shop.jobs, jobs.map(&:id), [ @shop.key("Customer phone") ])
    event = Event.where("id > ?", start).sole
    assert_equal [ "table.recalculated", @shop.jobs.id, @shop.jobs.id ], [ event.kind, event.page_id, event.table_id ]
    assert_equal({ "fields" => [ @shop.key("Customer phone") ], "rows" => jobs.size }, event.payload)
    assert_empty hook.deliveries
  end

  test "a recalculation in the background is one table.recalculated event per chunk" do
    task = BulkTask.create!(kind: "recalculate", table: @shop.customers, member: members(:owner), items: [ @shop.acme.id ], total: 1,
      options: { "dirty" => [ @shop.key("Total") ] })
    Page.where(id: @shop.acme.id).update_all([ "vals = json_set(vals, ?, 1)", "$.\"#{@shop.key("Total")}\"" ])
    start = Event.maximum(:id)
    Rows::Recalculation.new(task).call([ @shop.acme.id ])
    assert_equal [ [ "table.recalculated", { "fields" => [ @shop.key("Total") ], "rows" => 1 } ] ], Event.where("id > ?", start).map { [ it.kind, it.payload ] }
  end

  test "a shape change that rewrites values is one field event with the number of rows changed" do
    jobs = create_jobs_table
    shape = Fields::Shape.new(members(:owner), jobs.table)
    start = Event.maximum(:id)
    shape.update_choices(jobs.status, [ { "id" => jobs.open, "name" => "Open" } ])
    assert_equal [ [ "field.updated", 1 ] ], Event.where("id > ?", start).map { [ it.kind, it.payload["rows_changed"] ] }

    start = Event.maximum(:id)
    shape.retype(jobs.price.reload, type: "text")
    assert_equal [ [ "field.updated", 2 ] ], Event.where("id > ?", start).map { [ it.kind, it.payload["rows_changed"] ] }

    start = Event.maximum(:id)
    shape.delete(jobs.price.reload)
    assert_equal [ [ "field.deleted", 2 ] ], Event.where("id > ?", start).map { [ it.kind, it.payload["rows_changed"] ] }

    start = Event.maximum(:id)
    shape.rename(jobs.status.reload, "State")
    assert_equal [ [ "field.updated", nil ] ], Event.where("id > ?", start).map { [ it.kind, it.payload["rows_changed"] ] }
  end

  test "a formula added and worked out in every row is the field event alone" do
    start = Event.maximum(:id)
    add_field(@shop.jobs, "Double", "formula", { "formula" => "{Price} * 2" })
    assert_equal [ "field.created" ], Event.where("id > ?", start).pluck(:kind)
  end
end

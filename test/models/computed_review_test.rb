require "test_helper"
require "fugit"

# The cases the first review found: a broken formula's dependents, results
# too large to store, errors in filters and sorts, dates in rollups, the
# workspace's time zone, a linked table deleted or in the trash, and tasks
# left behind by a restart.
class ComputedReviewTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @shop = create_shop }

  test "what reads a broken formula is an error naming it, here and on another table, and right again once it is fixed" do
    double = add_field(@shop.jobs, "Double", "formula", { "formula" => "{Amount} * 2" })
    shown = add_field(@shop.customers, "Doubled", "rollup", { "link" => @shop.key("Jobs"), "field" => double.key, "function" => "sum" })
    looked = add_field(@shop.customers, "Doubles", "lookup", { "link" => @shop.key("Jobs"), "field" => double.key })
    assert_equal 300, value(@shop.acme, shown)

    Fields::Shape.new(members(:owner), @shop.jobs).delete(@shop.fields["Qty"])
    broken = "Qty was deleted, and this formula reads it. Change the formula to take it out."
    [ @shop.deck, @shop.fence ].each do |job|
      assert_equal broken, @shop.value(job, "Amount")["error"]
      assert_equal "Amount has an error: #{broken}", value(job, double)["error"]
    end
    assert_equal "Double has an error: #{broken}", value(@shop.acme, shown)["error"]
    assert_equal "Double has an error: #{broken}", value(@shop.acme, looked)["error"]
    write_values(@shop, @shop.deck, { "Price" => "20" })
    assert_equal "Amount has an error: #{broken}", value(@shop.deck, double)["error"], "a later write does not bring back a number"

    assert Fields::Shape.new(members(:owner), @shop.jobs).update_options(@shop.fields["Amount"].reload, { "formula" => "{Price} * 2" }).ok?
    assert_equal 40, @shop.value(@shop.deck, "Amount")
    assert_equal 80, value(@shop.deck, double)
    assert_equal 80 + 400, value(@shop.acme, shown)
    assert_equal [ 80, 400 ], value(@shop.acme, looked)
  end

  test "a result too large to store is an error, and the member's edit is kept" do
    result = write_values(@shop, @shop.deck, { "Price" => "1000000000", "Qty" => "1000000" })
    assert result.ok?
    assert_equal 1_000_000_000, @shop.value(@shop.deck, "Price")
    assert_equal Computed::Values::TOO_LARGE, @shop.value(@shop.deck, "Amount")["error"]
    assert_equal "Amount has an error: #{Computed::Values::TOO_LARGE}", @shop.value(@shop.acme, "Total")["error"]

    huge = add_field(@shop.jobs, "Huge", "formula", { "formula" => "{Price} * 10000000000000000" })
    assert_equal Computed::Values::TOO_LARGE, value(@shop.fence, huge)["error"], "adding such a formula works out every row"
  end

  test "storing any number a formula can give never raises" do
    numbers = %w[0 -0 1 -1 0.1 1e-30 -1e-30 1e14 999999999999999 999999999999999.4 999999999999999.5 1e15 -1e15 1e300 -1e300
      123456789012345678901234567890 0.1234567890123456789 NaN Infinity -Infinity].map { BigDecimal(it) }
    numbers += [ 1e308, -1e308, Float::NAN, Float::INFINITY, 0.1 + 0.2, 10**20, -(10**20) ].map { it }
    numbers.each do |number|
      stored = Computed::Values.stored(number.is_a?(BigDecimal) ? number : BigDecimal(number.to_s)) rescue Computed::Values.stored_number(number)
      if stored.is_a?(Hash)
        assert_includes [ Computed::Values::TOO_LARGE, Computed::Values::NOT_A_NUMBER ], stored["error"], number.to_s
      else
        assert_kind_of Numeric, stored, number.to_s
        assert_operator stored.abs, :<, Computed::Values::LARGEST, number.to_s
        assert_equal stored, JSON.parse(JSON.generate([ stored ])).first, "#{number} reads back as stored"
      end
    end
  end

  test "one row that cannot be worked out does not stop the others or lose the edit" do
    plan_class = Computed::Plan
    broken_row = @shop.deck.id
    Computed::Values.singleton_class.alias_method(:original_input, :input)
    Computed::Values.define_singleton_method(:input) do |field, row, titles: {}|
      raise "boom" if row.id == broken_row
      original_input(field, row, titles: titles)
    end
    Rows::Write.new(members(:owner)).recalculate(@shop.jobs, [ @shop.deck.id, @shop.fence.id ], :all)
    assert_equal Rows::Write::Recalc::UNWORKABLE, @shop.value(@shop.deck, "Amount")["error"]
    assert_equal 100, @shop.value(@shop.fence, "Amount")
    assert plan_class
  ensure
    Computed::Values.singleton_class.alias_method(:input, :original_input)
  end

  test "an error matches only 'is an error' and 'is not empty', and sorts last after blanks either way" do
    ratio = add_field(@shop.jobs, "Ratio", "formula", { "formula" => "{Price} / ({Qty} - 4)" })
    gate = Rows::Write.new(members(:owner)).create(@shop.jobs, { @shop.key("Job name") => "Gate" }).row
    assert_equal "Error", ratio.value_type.format(value(@shop.deck, ratio))
    titles = ->(**query) { Rows::Query.new(@shop.jobs, member: members(:owner), **query).result.rows.map(&:title) }
    filter = ->(op, value = nil) { titles.call(filters: [ { "field" => ratio.key, "op" => op, "value" => value }.compact ]) }

    assert_equal [ "Fence" ], filter.call(">", "-1000")
    assert_equal %w[Fence Gate], filter.call("!=", "5").sort, "a blank is not 5; an error is nothing"
    assert_equal [ "Deck" ], filter.call("is_error")
    assert_equal [ "Gate" ], filter.call("is_empty")
    assert_equal %w[Deck Fence], filter.call("is_not_empty").sort
    assert_equal %w[Fence Gate Deck], titles.call(sorts: [ { "field" => ratio.key, "direction" => "asc" } ])
    assert_equal %w[Fence Gate Deck], titles.call(sorts: [ { "field" => ratio.key, "direction" => "desc" } ])
    assert gate
  end

  test "a rollup's earliest and latest dates compare as dates" do
    due = add_field(@shop.jobs, "Visit", "date", { "include_time" => true })
    first = add_field(@shop.customers, "First visit", "rollup", { "link" => @shop.key("Jobs"), "field" => due.key, "function" => "min" })
    last = add_field(@shop.customers, "Last visit", "rollup", { "link" => @shop.key("Jobs"), "field" => due.key, "function" => "max" })
    set(@shop.deck, due, "2026-11-29T09:00:00-05:00") # 14:00 UTC
    set(@shop.fence, due, "2026-11-29T13:30:00Z")
    assert_equal "2026-11-29T13:30:00Z", value(@shop.acme, first)
    assert_equal "2026-11-29T14:00:00Z", value(@shop.acme, last)
    dates = add_field(@shop.jobs, "Start", "date")
    early = add_field(@shop.customers, "Earliest start", "rollup", { "link" => @shop.key("Jobs"), "field" => dates.key, "function" => "min" })
    set(@shop.deck, dates, "0999-01-01")
    set(@shop.fence, dates, "2026-01-01")
    assert_equal "0999-01-01", value(@shop.acme, early)
  end

  test "TODAY is the workspace's date, from DATUM_TIME_ZONE" do
    today = add_field(@shop.jobs, "Today", "formula", { "formula" => "TODAY()" })
    travel_to Time.utc(2026, 11, 30, 0, 43) do
      with_zone("America/New_York") { write_values(@shop, @shop.deck, { "Qty" => "5" }) }
      assert_equal "2026-11-29", value(@shop.deck, today)
      with_zone(nil) { write_values(@shop, @shop.deck, { "Qty" => "6" }) }
      assert_equal "2026-11-30", value(@shop.deck, today)
    end
    with_zone("Not/AZone") { assert_raises(ArgumentError) { Datum.time_zone } }
  end

  test "the workspace's time zone, once saved, decides TODAY over DATUM_TIME_ZONE" do
    today = add_field(@shop.jobs, "Today", "formula", { "formula" => "TODAY()" })
    travel_to Time.utc(2026, 11, 30, 0, 43) do
      with_zone("America/New_York") do
        assert_equal "America/New_York", Workspace.current.zone_name, "a new workspace starts with DATUM_TIME_ZONE"
      end
      with_zone("Asia/Tokyo") { write_values(@shop, @shop.deck, { "Qty" => "5" }) }
      assert_equal "2026-11-29", value(@shop.deck, today), "the saved zone wins over a later DATUM_TIME_ZONE"
      workspace = Workspace.current
      assert_not workspace.change_time_zone("Mars/Olympus_Mons", by: members(:owner))
      assert_equal [ "Time zone must be a time zone from the list" ], workspace.errors.full_messages
    end
  end

  test "changing the time zone works out what reads the time again, through a task" do
    travel_to Time.utc(2026, 11, 30, 0, 43) do
      today = add_field(@shop.jobs, "Today", "formula", { "formula" => "TODAY()" })
      assert_equal "2026-11-30", value(@shop.fence, today)
      perform_enqueued_jobs do
        assert_difference -> { BulkTask.where(kind: "recalculate", table_id: @shop.jobs.id).count }, 1 do
          assert Workspace.current.change_time_zone("America/Los_Angeles", by: members(:owner))
        end
      end
      assert_equal [ "2026-11-29" ], [ @shop.deck, @shop.fence ].map { value(it, today) }.uniq
      assert_no_difference -> { BulkTask.count } do
        assert Workspace.current.change_time_zone("America/Los_Angeles", by: members(:owner))
      end
    end
  end

  test "the daily recalculation works only once the workspace's date has moved on" do
    today = add_field(@shop.jobs, "Today", "formula", { "formula" => "TODAY()" })
    Workspace.current.change_time_zone("America/New_York", by: members(:owner))
    travel_to Time.utc(2026, 12, 1, 4, 50) do # 23:50 on 30 November in New York
      RecalculateTodayJob.perform_now
      assert_equal "2026-11-30", value(@shop.fence, today)
    end
    travel_to Time.utc(2026, 12, 1, 5, 5) do # 00:05 on 1 December
      RecalculateTodayJob.perform_now
      assert_equal "2026-12-01", value(@shop.fence, today)
      fence = Page.find(@shop.fence.id)
      fence.update_column(:vals, JSON.generate(fence.values.merge(today.key => "stale")))
      RecalculateTodayJob.perform_now
      assert_equal "stale", value(@shop.fence, today), "the same date is not worked out twice"
    end
    schedule = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "recalculate_today", "schedule")
    assert_equal 15 * 60, Fugit.parse(schedule).rough_frequency
  end

  test "a table deleted for good takes the links to it with it, and what read them names it" do
    customers = Page.find(@shop.customers.id)
    customers.trash(by: members(:owner))
    reading = Rows::Json.row(Page.find(@shop.deck.id), @shop.jobs.fields.to_a, access: Access.new(members(:owner)))
    assert_equal({ "hidden" => 1, "trashed" => "Customers is in the trash" }, reading[:values][@shop.key("Customer")])
    assert_equal "Customers is in the trash", reading[:values][@shop.key("Customer phone")]["trashed"]

    warning = ApplicationController.helpers.trash_warning(customers.reload, access: Access.new(members(:owner)))
    assert_includes warning, "The link field Customer in Jobs will be deleted too, and anything reading them will show an error."

    last = Change.maximum(:id)
    customers.reload.destroy_for_good(by: members(:owner))
    assert_not Field.exists?(@shop.fields["Customer"].id)
    assert_equal "The table Customer linked to was deleted.", @shop.value(@shop.deck, "Customer phone")["error"]
    assert_nil @shop.value(@shop.deck, "Customer")
    assert Change.where(id: (last + 1)..).exists?(page_id: @shop.jobs.id, field_key: @shop.key("Customer"), new_value: nil)
  end

  test "a task left with no worker is picked up and finishes, in any environment" do
    task = BulkTask.create!(kind: "link", table: @shop.customers, member: members(:owner), items: [ [ "add", @shop.deck.id ] ], total: 1,
      options: { "row" => @shop.birch.id, "key" => @shop.key("Jobs") }, state: "running")
    ResumeTasksJob.perform_now(all: true)
    perform_enqueued_jobs
    assert task.reload.finished?
    assert_equal [ @shop.deck.id ], @shop.value(@shop.birch, "Jobs")
    assert_equal "ResumeTasksJob", ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("development", "resume_tasks", "class")
  end

  test "grouping by a formula keeps blanks and errors in groups of their own" do
    ratio = add_field(@shop.jobs, "Ratio", "formula", { "formula" => "{Price} / ({Qty} - 4)" })
    Rows::Write.new(members(:owner)).create(@shop.jobs, { @shop.key("Job name") => "Gate" })
    groups = Rows::Query.new(@shop.jobs, member: members(:owner), group_by: { "field" => ratio.key }).result.groups
    assert_equal [ 1, 1, 1 ], groups.map { it[:count] }
    assert_in_delta(-33.333333333333, groups[0][:value], 0.000001)
    assert_nil groups[1][:value], "the blank row"
    assert Field::Types::Computed.error?(groups[2][:value]), "the error row, last"
  end

  test "a formula's text is at most as long as a long text holds" do
    notes = add_field(@shop.jobs, "Notes", "long_text")
    echo = add_field(@shop.jobs, "Echo", "formula", { "formula" => Array.new(20) { "{Notes}" }.join(" & ") })
    set(@shop.deck, notes, "x" * 10_000)
    assert_equal Computed::Values::TOO_LONG, value(@shop.deck, echo)["error"]
    set(@shop.deck, notes, "x" * 10)
    assert_equal "x" * 200, value(@shop.deck, echo)
  end

  test "a task left behind by a restart is started again, whatever started it" do
    task = BulkTask.create!(kind: "recalculate", table: @shop.jobs, member: members(:owner), items: [ @shop.deck.id ], total: 1,
      options: { "dirty" => "all" }, state: "running")
    task.update_columns(updated_at: 5.minutes.ago)
    fresh = BulkTask.create!(kind: "recalculate", table: @shop.jobs, member: members(:owner), items: [ @shop.fence.id ], total: 1,
      options: { "dirty" => "all" }, state: "running")
    assert_enqueued_with(job: BulkTaskJob, args: [ task ]) { ResumeTasksJob.perform_now }
    assert_equal "queued", task.reload.state
    assert_equal "running", fresh.reload.state
    assert_equal "ResumeTasksJob", ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "resume_tasks", "class")
  end

  private
    def value(row, field) = Page.find(row.id).values[field.key]

    def set(row, field, raw)
      assert Rows::Write.new(members(:owner)).update(Page.find(row.id), { field.key => raw }).ok?
    end

    def with_zone(name)
      before = ENV["DATUM_TIME_ZONE"]
      ENV["DATUM_TIME_ZONE"] = name
      yield
    ensure
      ENV["DATUM_TIME_ZONE"] = before
    end
end

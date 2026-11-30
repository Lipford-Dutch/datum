require "test_helper"

# A calendar reads exactly the rows whose dates fall in a range, a spanning
# row on every range it touches, and the rows with no date apart.
class ViewsCalendarTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @due = add_field(@jobs.table, "Due", "date")
    @until = add_field(@jobs.table, "Until", "date")
    @at = add_field(@jobs.table, "At", "date", { include_time: true })
    @edit = Views::Edit.new(members(:editor), @jobs.table)
    @write = Rows::Write.new(members(:editor))
  end

  test "a new calendar takes the first date field; only date fields fit, and a deleted one is dropped" do
    calendar = @edit.create("layout" => "calendar").view
    assert_equal [ "calendar", @due.key, nil ], [ calendar.layout, calendar.date_field, calendar.end_date_field ]

    result = @edit.update(calendar, "date_field" => @jobs.price.key)
    assert_equal [ "A calendar places rows by a date field or a formula that works out a date, and Price is neither." ], result.problems
    result = @edit.update(calendar, "end_date_field" => @due.key)
    assert_equal [ "The end date must be another field than the date." ], result.problems

    assert @edit.update(calendar, "end_date_field" => @until.key).ok?
    Fields::Shape.new(members(:editor), @jobs.table).delete(@until)
    assert_equal [ @due.key, nil ], [ calendar.reload.date_field, calendar.end_date_field ]
    assert calendar.valid?
  end

  test "a month holds exactly the rows dated in it, a spanning row in each month it touches" do
    add = lambda { |name, due = nil, finish = nil| @write.create(@jobs.table, { @jobs.name.key => name, @due.key => due, @until.key => finish }.compact).row }
    add.("Before", "2026-10-31")
    add.("First", "2026-11-01")
    add.("Last", "2026-11-30")
    add.("After", "2026-12-01")
    add.("Spans", "2026-10-28", "2026-11-02")
    add.("Spans out", "2026-11-29", "2026-12-03")
    add.("Backwards", "2026-11-10", "2026-10-01")
    add.("No date")
    calendar = Views::Calendar.new(@edit.create("layout" => "calendar", "end_date_field" => @until.key).view, members(:viewer))

    november = calendar.rows(from: "2026-11-01", to: "2026-12-01").rows.map(&:title)
    assert_equal [ "Spans", "First", "Backwards", "Spans out", "Last" ], november
    assert_equal [ "Spans out", "After" ], calendar.rows(from: "2026-12-01", to: "2027-01-01").rows.map(&:title)
    assert_equal [ "Roof", "Fence", "No date" ], calendar.undated.rows.map(&:title)

    without_end = Views::Calendar.new(@edit.create("layout" => "calendar").view, members(:viewer))
    assert_equal [ "First", "Backwards", "Spans out", "Last" ], without_end.rows(from: "2026-11-01", to: "2026-12-01").rows.map(&:title)
  end

  test "a field with a time compares instants: the range's edges are the member's own midnights" do
    add = ->(name, at) { @write.create(@jobs.table, { @jobs.name.key => name, @at.key => at }).row }
    add.("Late on the 30th in New York", "2026-11-30T23:30:00-05:00") # 04:30 UTC on 1 December
    add.("Early on the 1st", "2026-11-01T00:10:00-05:00")
    calendar = Views::Calendar.new(@edit.create("layout" => "calendar", "date_field" => @at.key).view, members(:viewer))

    in_new_york = calendar.rows(from: "2026-11-01T00:00:00-05:00", to: "2026-12-01T00:00:00-05:00").rows.map(&:title)
    assert_equal [ "Early on the 1st", "Late on the 30th in New York" ], in_new_york
    in_utc = calendar.rows(from: "2026-11-01", to: "2026-12-01").rows.map(&:title)
    assert_equal [ "Early on the 1st" ], in_utc
  end

  test "a range that is not two dates is refused with a sentence" do
    calendar = Views::Calendar.new(@edit.create("layout" => "calendar").view, members(:viewer))
    error = assert_raises(Rows::Query::Invalid) { calendar.rows(from: "soon", to: "2026-12-01") }
    assert_equal [ "A date range's from and to are dates, like 2026-11-29, or times, like 2026-11-29T14:02:00-05:00." ], error.problems
    error = assert_raises(Rows::Query::Invalid) { calendar.rows(from: "2026-11-01", to: "") }
    assert_equal [ "A date range needs a from and a to." ], error.problems
  end

  test "10,000 rows across a year: a month reads only its own" do
    days = (Date.new(2026, 1, 1)..Date.new(2026, 12, 31)).to_a
    @write.create_rows(@jobs.table, 10_000.times.map { |i| { @jobs.name.key => "Row #{i}", @due.key => days[i % days.size].iso8601 } })
    calendar = Views::Calendar.new(@edit.create("layout" => "calendar").view, members(:viewer))

    result = calendar.rows(from: "2026-02-01", to: "2026-03-01")
    expected = 10_000.times.count { days[it % days.size].month == 2 }
    assert_equal expected, result.total
    assert_equal [ Views::Calendar::PAGE, expected ].min, result.rows.size
    assert result.rows.all? { it.values[@due.key].start_with?("2026-02-") }
  end

  test "a day's list reads a few rows at a time (M14): limit under a page, anything else a page" do
    calendar = @edit.create("layout" => "calendar").view
    @write.update(@jobs.roof, { @due.key => "2026-11-10" })
    @write.update(@jobs.fence, { @due.key => "2026-11-10" })
    reading = Views::Calendar.new(calendar, members(:editor))
    first = reading.rows(from: "2026-11-10", to: "2026-11-11", limit: "1")
    assert_equal [ 1, 2 ], [ first.rows.size, first.total ]
    second = reading.rows(from: "2026-11-10", to: "2026-11-11", offset: 1, limit: "1")
    assert_equal 1, second.rows.size
    assert_not_equal first.rows.first.id, second.rows.first.id
    assert_equal 2, reading.rows(from: "2026-11-10", to: "2026-11-11", limit: "9999").rows.size
  end
end

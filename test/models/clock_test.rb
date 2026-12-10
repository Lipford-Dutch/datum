require "test_helper"

# One clock for every time a member reads or writes: the workspace's (#49).
class ClockTest < ActiveSupport::TestCase
  setup { Workspace.current.update!(time_zone: "America/New_York") }

  test "a time reads on the workspace's clock, summer and winter, from a time or its stored text" do
    assert_equal "2026-07-01 08:00", Clock.stamp(Time.utc(2026, 7, 1, 12))
    assert_equal "2026-11-30 21:30:05", Clock.stamp("2026-12-01T02:30:05Z", seconds: true)
    assert_equal "2026-11-30", Clock.day("2026-12-01T02:30:05Z")
    travel_to(Time.utc(2026, 12, 1, 2)) { assert_equal Date.new(2026, 11, 30), Clock.today }
  end

  test "a change of zone is read at once" do
    assert_equal "2026-12-01 07:00", Clock.stamp(Time.utc(2026, 12, 1, 12))
    Workspace.current.update!(time_zone: "Asia/Tokyo")
    assert_equal "2026-12-01 21:00", Clock.stamp(Time.utc(2026, 12, 1, 12))
  end

  test "a date with a time is written, shown and edited on the workspace's clock, and stored in UTC" do
    type = add_field(create_jobs_table.table, "Visit", "date", { "include_time" => true }).value_type
    assert_equal "2026-12-01T19:30:00Z", type.cast("2026-12-01T14:30")
    assert_equal "2026-07-01T18:30:00Z", type.cast("2026-07-01 14:30"), "summer time"
    assert_equal "2026-12-01T14:30:00Z", type.cast("2026-12-01T14:30Z"), "an offset is taken at its word"
    assert_equal "2026-12-01 14:30", type.format("2026-12-01T19:30:00Z")
    assert_equal "2026-12-01T14:30:00", type.input("2026-12-01T19:30:00Z")
    assert_equal type.cast(type.input("2026-12-01T19:30:05Z")), "2026-12-01T19:30:05Z"
  end

  test "a time that becomes a day is the day it fell on here" do
    jobs = create_jobs_table
    visit = add_field(jobs.table, "Visit", "date", { "include_time" => true })
    Rows::Write.new(members(:owner)).update(jobs.roof, { visit.key => "2026-12-01T02:30:00Z" })
    Fields::Shape.new(members(:owner), jobs.table).retype(visit.reload, type: "date", options: { "include_time" => false })
    assert_equal "2026-11-30", jobs.roof.reload.value(visit.reload)
  end
end

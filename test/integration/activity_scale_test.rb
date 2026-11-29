require "test_helper"

# A row with 5,000 changes: the panel loads 50 and pages the rest, and a
# batch costs the same number of queries as one from a short log.
class ActivityScaleTest < ActionDispatch::IntegrationTest
  setup do
    travel_to(3.days.ago) do
      @jobs = create_jobs_table
      @note = add_field(@jobs.table, "Note", "text")
    end
    @row = @jobs.roof
    log_changes(@row, 5_000)
    log_changes(@jobs.fence, 60)
    comment!(members(:viewer), @row, "<p>Latest word</p>")
  end

  test "the panel loads 50 entries, newest first, and pages through the rest" do
    activity = Activity.new(@row)
    assert_equal 50, activity.entries.size
    assert activity.entries.first.comment?
    assert_equal "Eddie Editor changed Note from v4999 to v5000", activity.sentences.for(activity.entries.second.record)

    seen = activity.entries.map { [ it.rank, it.id ] }
    cursor = activity.next_cursor
    while cursor
      batch = Activity.new(@row, cursor: cursor)
      seen.concat(batch.entries.map { [ it.rank, it.id ] })
      cursor = batch.next_cursor
    end
    assert_equal 5_000 + 3 + 1, seen.size, "every change (Roof's three at creation too) and the comment, once each"
    assert_equal seen.uniq.size, seen.size
  end

  test "a batch from 5,000 changes takes the queries one from a short log takes" do
    sign_in_as members(:editor)
    get page_activity_path(@jobs.fence) # the first request of a session does its own extra work
    cursor = Activity.new(@row).next_cursor
    deep = queries { get page_activity_path(@row, cursor: cursor) }
    assert_response :success
    assert_equal 50, css_select(".activity__entry").size

    cursor = Activity.new(@jobs.fence).next_cursor
    short = queries { get page_activity_path(@jobs.fence, cursor: cursor) }
    assert_equal short, deep, "the query count does not grow with the log"
    assert_operator deep, :<=, 14
  end

  private
    def log_changes(row, count)
      start = 2.days.ago
      Change.insert_all(count.times.map do |i|
        { page_id: row.id, field_key: @note.key, old_value: "v#{i}", new_value: "v#{i + 1}",
          member_id: members(:editor).id, created_at: start + i.seconds }
      end)
    end

    def queries
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end
end

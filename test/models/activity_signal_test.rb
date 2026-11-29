require "test_helper"
require "turbo/broadcastable/test_helper"

# A comment or a change signals the page's activity panel with no content:
# on the page's stream when it is open to every member, or to each member
# who may view it, on their own stream, when it is restricted.
class ActivitySignalTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    @jobs = create_jobs_table(parent: pages(:projects))
    @row = @jobs.roof
  end

  test "a change to a row and a comment on it signal its panel" do
    signals = capture_turbo_stream_broadcasts(Activity::Signal.stream(@row)) do
      Rows::Write.new(members(:editor)).update(@row, { @jobs.price.key => "7" })
      comment!(members(:viewer), @row)
    end
    assert_equal [ [ "reload_frame", "activity_list_#{@row.id}" ] ] * 2, signals.map { [ it["action"], it["target"] ] }
    assert signals.all? { it.css("template").all? { |template| template.inner_html.strip.empty? } }, "a signal carries no content"
  end

  test "a field change signals the table's panel" do
    signals = capture_turbo_stream_broadcasts(Activity::Signal.stream(@jobs.table)) { add_field(@jobs.table, "Crew", "text") }
    assert_equal [ "activity_list_#{@jobs.table.id}" ], signals.map { it["target"] }
  end

  test "under a restricted page, only members who may view it are signalled" do
    Sharing.new(members(:owner), pages(:projects)).tap { it.restrict }.add(members(:viewer), "view")
    signalled = ->(stream) { capture_turbo_stream_broadcasts(stream) { comment!(members(:owner), @row) }.map { it["target"] } }
    assert_equal [ "activity_list_#{@row.id}" ], signalled.(Page::Broadcasts.stream_for(members(:viewer)))
    assert_empty signalled.(Page::Broadcasts.stream_for(members(:editor)))
    assert_empty signalled.(Activity::Signal.stream(@row))
  end
end

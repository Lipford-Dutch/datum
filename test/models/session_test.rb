require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = members(:editor).sessions.create! }

  test "a session resumes until it has sat 30 days without use" do
    travel 29.days
    assert Session.resume(@session.id).mark_active
    travel 29.days
    assert_equal @session, Session.resume(@session.id), "using it moved the 30 days on"
    travel 31.days
    assert_nil Session.resume(@session.id)
  end

  test "a deactivated member's session does not resume" do
    members(:editor).update_columns(deactivated_at: Time.current)
    assert_nil Session.resume(@session.id)
  end

  test "a session and an event with the ids a restore goes on from work as any other (Datum::Restore)" do
    high = (Time.current.to_r * 1_000_000).to_i
    assert_equal high, Session.resume(members(:editor).sessions.create!(id: high).id).id
    event = Event.record!(kind: "page.body_updated", page: pages(:handbook), member: members(:editor))
    Event.where(id: event.id).update_all(id: high)
    agent = Member.add_agent(owner: members(:owner), name: "Reader", role: "editor")
    feed = Api::Events.new(agent).list("after" => high - 1)
    assert_equal [ [ high ], high ], [ feed["data"].map { it["id"] }, feed["next_after"] ]
  end

  test "sessions that can no longer resume are removed each day, and no other" do
    unused = members(:viewer).sessions.create!(last_active_at: 31.days.ago)
    nearly = members(:viewer).sessions.create!(last_active_at: 29.days.ago)
    RemoveOldSessionsJob.perform_now
    assert_not Session.exists?(unused.id)
    assert_equal [ @session, nearly ].sort_by(&:id), Session.where(id: [ @session.id, nearly.id ]).order(:id)
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    assert_includes recurring.values.map { it["class"] }, "RemoveOldSessionsJob"
  end

  test "nothing resumes without an id" do
    assert_nil Session.resume(nil)
  end
end

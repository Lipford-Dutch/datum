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

  test "nothing resumes without an id" do
    assert_nil Session.resume(nil)
  end
end

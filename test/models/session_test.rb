require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = members(:editor).sessions.create! }

  test "a session resumes until it has sat 30 days without use" do
    travel 29.days
    assert Session.resume(@session.secret).mark_active
    travel 29.days
    assert_equal @session, Session.resume(@session.secret), "using it moved the 30 days on"
    travel 31.days
    assert_nil Session.resume(@session.secret)
  end

  test "a deactivated member's session does not resume" do
    members(:editor).update_columns(deactivated_at: Time.current)
    assert_nil Session.resume(@session.secret)
  end

  test "only the secret resumes a session, and only its digest is kept" do
    assert_nil Session.resume(@session.id), "a cookie from before sessions had secrets"
    assert_nil Session.resume(@session.id.to_s)
    assert_nil Session.resume(@session.secret_digest)
    assert_not_includes @session.reload.attributes.values, @session.secret
    assert_nil Session.find(@session.id).secret
  end

  test "each session is made with a secret of the same form" do
    200.times { assert_match(/\A[a-z]\w{32}\z/, members(:editor).sessions.new.tap(&:valid?).secret) }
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

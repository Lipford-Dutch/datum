require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "connects with datum_session_id cookie" do
    session = members(:editor).sessions.create!(user_agent: "Test", ip_address: "127.0.0.1")
    cookies.signed[:datum_session_id] = session.id

    connect
    assert_equal members(:editor), connection.current_member
  end

  test "falls back to legacy session_id cookie" do
    session = members(:editor).sessions.create!(user_agent: "Test", ip_address: "127.0.0.1")
    cookies.signed[:session_id] = session.id

    connect
    assert_equal members(:editor), connection.current_member
  end

  test "rejects without a valid session cookie" do
    assert_reject_connection { connect }
  end
end

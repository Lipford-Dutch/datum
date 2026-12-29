require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "connects with the session cookie's secret" do
    cookies.signed[:datum_sign_in] = members(:editor).sessions.create!.secret

    connect
    assert_equal members(:editor), connection.current_member
  end

  test "rejects a cookie holding a session's id, by any name" do
    session = members(:editor).sessions.create!
    %i[datum_sign_in datum_session_id session_id].each do |name|
      cookies.signed[name] = session.id
      assert_reject_connection { connect }
    end
  end

  test "rejects a secret under the cookie's names before" do
    session = members(:editor).sessions.create!
    %i[datum_session_id session_id].each do |name|
      cookies.signed[name] = session.secret
      assert_reject_connection { connect }
    end
  end

  # What a restore can do (Datum::Restore): another install, the same signing
  # key, and the old cookie's session id given to someone else.
  test "rejects a cookie from other data whose session id is now someone else's" do
    old = members(:editor).sessions.create!
    cookies.signed[:datum_sign_in] = old.secret
    old.destroy
    members(:owner).sessions.create!(id: old.id)

    assert_reject_connection { connect }
  end

  test "rejects without a valid session cookie" do
    assert_reject_connection { connect }
  end
end

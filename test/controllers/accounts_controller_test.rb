require "test_helper"

class AccountsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:viewer) }

  test "a member changes their own name" do
    get account_path
    assert_response :success

    patch account_path, params: { member: { name: "Vera V" } }
    assert_redirected_to account_path
    assert_equal "Vera V", members(:viewer).reload.name
  end

  test "a member cannot change their own role from the account page" do
    patch account_path, params: { member: { name: "Vera", role: "owner" } }
    assert members(:viewer).reload.viewer? && !members(:viewer).editor?
  end

  test "changing the password needs the current one" do
    patch account_password_path, params: { member: { current_password: "not my password",
      password: "a brand new password", password_confirmation: "a brand new password" } }

    assert_response :unprocessable_entity
    assert_select ".flash--alert", /Current password is invalid/
  end

  test "changing the password ends the member's other sessions and keeps this one" do
    other = members(:viewer).sessions.create!

    patch account_password_path, params: { member: { current_password: SessionTestHelper::PASSWORD,
      password: "a brand new password", password_confirmation: "a brand new password" } }

    assert_redirected_to account_path
    assert_not Session.exists?(other.id)
    get account_path
    assert_response :success, "this session goes on"
  end

  test "a password form with fields missing is refused, not an error" do
    patch account_password_path, params: { member: { password: "a brand new password" } }
    assert_response :unprocessable_entity
  end

  test "signed out, the account page sends you to sign in" do
    sign_out
    get account_path
    assert_redirected_to new_session_path
  end
end

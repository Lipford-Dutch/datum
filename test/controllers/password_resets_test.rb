require "test_helper"

# Opening a password reset link an owner made.
class PasswordResetsTest < ActionDispatch::IntegrationTest
  NEW = { password: "a brand new password", password_confirmation: "a brand new password" }.freeze

  setup do
    @reset = members(:editor).password_resets.create!(created_by: members(:owner))
    @link = password_reset_path(token: @reset.token)
  end

  test "a reset link works once and ends the member's other sessions" do
    other_session = members(:editor).sessions.create! # signed in on another browser

    get @link
    assert_response :success
    assert_select "#sidebar", false

    patch password_reset_path, params: { token: @reset.token, member: NEW }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success, "signed in with the new password"
    assert_not Session.exists?(other_session.id)

    patch password_reset_path, params: { token: @reset.token, member: NEW }
    assert_response :gone
    assert_select "h1", "This reset link no longer works"

    sign_out
    sign_in_as members(:editor), password: NEW[:password]
  end

  test "a reset link does not work after 24 hours" do
    travel 24.hours + 1.minute
    get @link
    assert_response :gone
  end

  test "a refused password keeps the link working" do
    patch password_reset_path, params: { token: @reset.token, member: { password: "short", password_confirmation: "short" } }
    assert_response :unprocessable_entity
    assert @reset.reload.usable?
  end

  test "resetting is rate limited per link, whatever the client address" do
    10.times do |i|
      patch password_reset_path, params: { token: @reset.token, member: { password: "short", password_confirmation: "short" } },
        headers: { "X-Forwarded-For" => "203.0.113.#{i + 1}" }
      assert_response :unprocessable_entity
    end
    patch password_reset_path, params: { token: @reset.token, member: NEW }, headers: { "X-Forwarded-For" => "198.51.100.1" }
    assert_redirected_to new_session_path
    assert_match(/Too many attempts/, flash[:alert])
    assert @reset.reload.usable?
  end
end

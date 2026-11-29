require "test_helper"

# Opening a password reset link an owner made.
class PasswordResetsTest < ActionDispatch::IntegrationTest
  NEW = { password: "a brand new password", password_confirmation: "a brand new password" }.freeze

  setup do
    @reset = members(:editor).password_resets.create!(created_by: members(:owner))
    @link = password_reset_path(@reset.token)
  end

  test "a reset link works once and ends the member's other sessions" do
    other_session = members(:editor).sessions.create! # signed in on another browser

    get @link
    assert_response :success
    assert_select "#sidebar", false

    patch @link, params: { member: NEW }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success, "signed in with the new password"
    assert_not Session.exists?(other_session.id)

    patch @link, params: { member: NEW }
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
    patch @link, params: { member: { password: "short", password_confirmation: "short" } }
    assert_response :unprocessable_entity
    assert @reset.reload.usable?
  end
end

require "test_helper"

# A null byte anywhere in a form's parameters gets 400, never a 500.
class NullBytesTest < ActionDispatch::IntegrationTest
  PASSWORD = SessionTestHelper::PASSWORD

  test "sign-in" do
    post session_path, params: { email: "olive\0@example.com", password: PASSWORD }
    assert_response :bad_request
    post session_path, params: { email: "olive@example.com", password: "correct\0horse battery" }
    assert_response :bad_request
  end

  test "setup" do
    [ Page, Member ].each(&:delete_all)
    post setup_path, params: { member: { name: "Ann", email: "ann\0@example.com", password: PASSWORD, password_confirmation: PASSWORD } }
    assert_response :bad_request
    assert_equal 0, Member.count
  end

  test "join and reset" do
    invite = Invite.create!(role: "editor", created_by: members(:owner))
    post join_path, params: { token: invite.token, member: { name: "N", email: "n@example.com", password: "pass\0word long enough", password_confirmation: "x" } }
    assert_response :bad_request
    get join_path(token: "#{invite.token}\0")
    assert_response :bad_request

    reset = members(:editor).password_resets.create!(created_by: members(:owner))
    patch password_reset_path, params: { token: reset.token, member: { password: "\0" * 12, password_confirmation: "\0" * 12 } }
    assert_response :bad_request
    assert invite.reload.usable? && reset.reload.usable?
  end

  test "a null byte in a parameter name, signed in" do
    sign_in_as members(:owner)
    patch account_path, params: { member: { "na\0me" => "x" } }
    assert_response :bad_request
  end
end

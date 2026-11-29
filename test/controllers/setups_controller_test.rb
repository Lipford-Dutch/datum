require "test_helper"

class SetupsControllerTest < ActionDispatch::IntegrationTest
  OWNER = { name: "Ann Owner", email: "ann@example.com", password: "correct horse battery",
            password_confirmation: "correct horse battery" }.freeze

  test "with no members, every page sends the visitor to /setup" do
    [ Page, Member ].each(&:delete_all)

    [ root_path, new_session_path, members_path, account_path, "/join?token=anything", "/reset?token=anything" ].each do |path|
      get path
      assert_redirected_to setup_path, "#{path} should go to setup"
    end
    post session_path, params: { email: "a@example.com", password: "x" }
    assert_redirected_to setup_path

    get setup_path
    assert_response :success
    assert_select "h1", "Set up datum"
    assert_select "#sidebar", false, "signed-out screens show no sidebar"
  end

  test "setup creates the owner, signs them in, and then answers 404" do
    [ Page, Member ].each(&:delete_all)

    post setup_path, params: { member: OWNER.merge(role: "viewer") }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success

    owner = Member.sole
    assert owner.owner?

    get setup_path
    assert_response :not_found
    post setup_path, params: { member: OWNER.merge(email: "second@example.com") }
    assert_response :not_found
    assert_equal 1, Member.count
  end

  test "setup refuses a password shorter than 12 characters" do
    [ Page, Member ].each(&:delete_all)

    post setup_path, params: { member: OWNER.merge(password: "short", password_confirmation: "short") }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /Password is too short/
    assert_equal 0, Member.count
  end

  test "once members exist /setup answers 404 signed in or not" do
    get setup_path
    assert_response :not_found

    sign_in_as members(:owner)
    get setup_path
    assert_response :not_found
  end
end

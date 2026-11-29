require "test_helper"

# An owner makes an invite link; someone opens it and joins.
class InvitesTest < ActionDispatch::IntegrationTest
  DETAILS = { name: "Nina New", email: "nina@example.com", password: "correct horse battery",
              password_confirmation: "correct horse battery" }.freeze

  test "an owner creates an invite link that works once" do
    token = create_invite("viewer")
    sign_out

    get join_path(token: token)
    assert_response :success
    assert_select "#sidebar", false
    assert_select "p", /invited as viewer/

    post join_path, params: { token: token, member: DETAILS }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success, "the new member is signed in"
    assert Member.find_by(email: "nina@example.com").viewer?
    sign_out

    get join_path(token: token)
    assert_response :gone
    assert_select "h1", "This invite link no longer works"
    post join_path, params: { token: token, member: DETAILS.merge(email: "second@example.com") }
    assert_response :gone
    assert_not Member.exists?(email: "second@example.com")
  end

  test "an invite link does not work after 7 days" do
    token = create_invite("editor")
    travel 7.days + 1.minute

    get join_path(token: token)
    assert_response :gone
    assert_select "h1", "This invite link no longer works"
  end

  test "a revoked invite link does not work" do
    token = create_invite("editor")
    delete members_invite_path(Invite.last)
    assert_redirected_to members_path

    get join_path(token: token)
    assert_response :gone
  end

  test "a link that never existed gets the same plain message" do
    get join_path(token: "made-up-token")
    assert_response :gone
    get join_path
    assert_response :gone
    assert_select "h1", "This invite link no longer works"
  end

  test "invalid details show the form again and keep the link working" do
    token = create_invite("editor")

    post join_path, params: { token: token, member: DETAILS.merge(password: "short", password_confirmation: "short") }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /Password is too short/
    assert Invite.last.usable?
  end

  test "the invite link carries its token as a query parameter" do
    sign_in_as members(:owner)
    post members_invites_path, params: { invite: { role: "editor" } }
    link = URI(flash[:link])
    assert_equal "/join", link.path
    assert_match(/\Atoken=[\w-]{40,}\z/, link.query)
  end

  test "joining is rate limited per link, whatever the client address" do
    token = create_invite("editor")
    sign_out
    bad = DETAILS.merge(password: "short", password_confirmation: "short")

    10.times do |i|
      post join_path, params: { token: token, member: bad }, headers: { "X-Forwarded-For" => "203.0.113.#{i + 1}" }
      assert_response :unprocessable_entity
    end
    post join_path, params: { token: token, member: DETAILS }, headers: { "X-Forwarded-For" => "198.51.100.1" }
    assert_redirected_to new_session_path
    assert_match(/Too many attempts/, flash[:alert])
    assert_not Member.exists?(email: DETAILS[:email])
  end

  private
    def create_invite(role)
      sign_in_as members(:owner)
      post members_invites_path, params: { invite: { role: role } }
      assert_redirected_to members_path
      Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
    end
end

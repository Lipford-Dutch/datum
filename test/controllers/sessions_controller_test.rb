require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  REFUSED = "That email and password do not match an active member."
  PROXY = { "REMOTE_ADDR" => "192.0.2.10" }.freeze # the trusted proxy in tests (config/application.rb)

  test "signed out, the home page sends you to sign in, and back after" do
    get root_path
    assert_redirected_to new_session_path

    get new_session_path
    assert_response :success
    assert_select "#sidebar", false, "signed-out screens show no sidebar"

    post session_path, params: { email: "Eddie@Example.com", password: PASSWORD }
    assert_redirected_to root_url
    follow_redirect!
    assert_response :success
  end

  test "a wrong email and a wrong password get the same message" do
    messages = [
      { email: "nobody@example.com", password: PASSWORD },
      { email: "eddie@example.com", password: "not the password" }
    ].map do |details|
      post session_path, params: details
      assert_redirected_to new_session_path
      flash[:alert]
    end

    assert_equal [ REFUSED, REFUSED ], messages
    get root_path
    assert_redirected_to new_session_path
  end

  test "a deactivated member cannot sign in" do
    post session_path, params: { email: "fran@example.com", password: PASSWORD }
    assert_equal REFUSED, flash[:alert]
    get root_path
    assert_redirected_to new_session_path
  end

  # The rows are changed directly: the browser still sends its cookie.
  test "a session asks for the password again 30 days after its last use, and its JSON gets 401" do
    sign_in_as members(:editor)
    session = members(:editor).sessions.sole

    session.update_columns(last_active_at: (30.days - 1.minute).ago)
    get root_path
    assert_response :success
    assert_in_delta Time.current, session.reload.last_active_at, 60, "using it starts the 30 days again"

    session.update_columns(last_active_at: (30.days + 1.minute).ago)
    assert_signed_out
  end

  test "a member deactivated since signing in is signed out at the next request" do
    sign_in_as members(:editor)
    get root_path
    assert_response :success

    members(:editor).update_columns(deactivated_at: Time.current)
    assert_signed_out
  end

  test "sign-in is rate limited" do
    10.times { post session_path, params: { email: "eddie@example.com", password: "not the password" } }
    post session_path, params: { email: "eddie@example.com", password: PASSWORD }

    assert_redirected_to new_session_path
    assert_match(/Too many attempts/, flash[:alert])
    get root_path
    assert_redirected_to new_session_path, "the right password is refused while limited"

    travel 3.minutes + 1.second
    sign_in_as members(:editor)
  end

  test "sign-in is rate limited per email, whatever the client address" do
    10.times do |i|
      post session_path, params: { email: "eddie@example.com", password: "guess #{i}" },
        headers: { "X-Forwarded-For" => "203.0.113.#{i + 1}" }, env: PROXY # M15: visitors behind the trusted proxy
    end
    post session_path, params: { email: " Eddie@Example.com ", password: PASSWORD }, headers: { "X-Forwarded-For" => "198.51.100.1" }, env: PROXY

    assert_match(/Too many attempts/, flash[:alert])
    get root_path
    assert_redirected_to new_session_path

    post session_path, params: { email: "vera@example.com", password: PASSWORD }, headers: { "X-Forwarded-For" => "198.51.100.2" }, env: PROXY
    assert_redirected_to root_url, "another member is not held off"
  end

  test "the session cookie is HttpOnly, SameSite=Lax and lasts 30 days" do
    sign_in_as members(:editor)

    cookie = response.headers["Set-Cookie"].then { Array(it).join("\n") }.lines.find { it.start_with?("datum_sign_in=") }
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=lax/i, cookie)
    expires = Time.httpdate(cookie[/expires=([^;]+)/i, 1])
    assert_in_delta 30.days.from_now, expires, 1.minute
  end

  test "a cookie holding a session's id, as before sessions had secrets, signs nobody in" do
    session = members(:editor).sessions.create!
    %w[session_id datum_session_id datum_sign_in].each do |name|
      jar = ActionDispatch::Cookies::CookieJar.build(ActionDispatch::TestRequest.create, {})
      jar.signed[name] = session.id
      cookies[name] = jar[name]
      get root_path
      assert_redirected_to new_session_path, name
    end
  end

  test "a browser with the cookie from before an update signs in once, and only its new cookie is kept" do
    secret = members(:editor).sessions.create!.secret
    jar = ActionDispatch::Cookies::CookieJar.build(ActionDispatch::TestRequest.create, {})
    jar.signed[:datum_session_id] = secret
    cookies[:datum_session_id] = jar[:datum_session_id]

    get root_path
    assert_redirected_to new_session_path
    assert cookies[:datum_session_id].blank?
    follow_redirect!
    assert_response :success

    sign_in_as members(:editor)
    assert cookies[:datum_sign_in].present?
    get root_path
    assert_response :success
  end

  # What a restore can do (Datum::Restore): another install, the same signing
  # key, and the old cookie's session id given to someone else.
  test "a cookie from other data whose session id is now someone else's signs nobody in" do
    sign_in_as members(:editor)
    get root_path
    assert_response :success
    old = members(:editor).sessions.sole
    old.destroy
    members(:owner).sessions.create!(id: old.id)

    get root_path
    assert_redirected_to new_session_path
  end

  test "using a session again after an hour keeps its cookie's secret" do
    sign_in_as members(:editor)
    2.times do
      travel 2.hours
      get root_path
      assert_response :success
      assert_match(/datum_sign_in=/, Array(response.headers["Set-Cookie"]).join)
    end
  end

  test "a session ends after 30 days without use" do
    sign_in_as members(:editor)

    travel 29.days
    get root_path
    assert_response :success

    travel 29.days
    get root_path
    assert_response :success, "use keeps it going"

    travel_to (30.days + 1.minute).from_now
    get root_path
    assert_redirected_to new_session_path
  end

  test "deactivating a member ends their open sessions at once" do
    sign_in_as members(:editor)
    members(:editor).deactivate

    get root_path
    assert_redirected_to new_session_path
  end

  test "sign out ends the session and clears the session cookie under each of its names" do
    sign_in_as members(:editor)
    cookies[:session_id] = "legacy-value"
    cookies[:datum_session_id] = "previous-value"
    session_id = members(:editor).sessions.sole.id

    delete session_path
    assert_redirected_to new_session_path
    assert_not Session.exists?(session_id)
    set_cookies = Array(response.headers["Set-Cookie"]).join("\n")
    assert_match(/^datum_sign_in=;/, set_cookies)
    assert_match(/^datum_session_id=;/, set_cookies)
    assert_match(/^session_id=;/, set_cookies)
    get root_path
    assert_redirected_to new_session_path
  end

  # M15: the limit per address counts the visitor a trusted proxy names, and
  # cannot be dodged by a visitor writing X-Forwarded-For themselves.
  test "the limit per address counts each visitor behind a trusted proxy, and a spoofed header from elsewhere is ignored" do
    11.times do |i|
      post session_path, params: { email: "nobody#{i}@example.com", password: "guess" },
        headers: { "X-Forwarded-For" => "203.0.113.#{i + 1}" }, env: PROXY
    end
    assert_equal REFUSED, flash[:alert], "eleven visitors behind the proxy are eleven addresses"
    assert_equal "203.0.113.11", request.remote_ip

    11.times do |i|
      post session_path, params: { email: "someone#{i}@example.com", password: "guess" },
        headers: { "X-Forwarded-For" => "198.51.100.#{i + 1}" }, env: { "REMOTE_ADDR" => "192.0.2.50" }
    end
    assert_match(/Too many attempts/, flash[:alert], "one visitor naming eleven addresses is one address")
    assert_equal "192.0.2.50", request.remote_ip
  end

  test "signing out, and a changed password, close the member's live connections, to connect again only if still signed in" do
    member = members(:editor)
    closed = -> { ActionCable.server.pubsub.broadcasts("action_cable/#{member.to_gid_param}").map { JSON.parse(it) } }
    sign_in_as member
    ActionCable.server.pubsub.clear
    sign_out
    assert_equal [ { "type" => "disconnect", "reconnect" => true } ], closed.call

    sign_in_as member
    patch account_password_path, params: { member: { current_password: "wrong", password: "a new long password", password_confirmation: "a new long password" } }
    assert_equal 1, closed.call.size, "a refused change closes nothing"
    patch account_password_path, params: { member: { current_password: SessionTestHelper::PASSWORD, password: "a new long password", password_confirmation: "a new long password" } }
    assert_equal 2, closed.call.size
    reset = PasswordReset.create!(member: member, created_by: members(:owner))
    assert reset.redeem(password: "another long password", password_confirmation: "another long password")
    assert_equal 3, closed.call.size
  end

  private
    PASSWORD = SessionTestHelper::PASSWORD

    # A page sends the browser to sign in; the grid's JSON gets 401.
    def assert_signed_out
      get root_path
      assert_redirected_to new_session_path
      get page_rows_path(pages(:handbook), format: :json)
      assert_response :unauthorized
    end
end

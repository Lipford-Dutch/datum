require "test_helper"

# Signed-in pages carry their member's id, responses say whom they are for,
# /session/check confirms a live session without renewing it, and sign-in
# only remembers safe same-site page visits.
class SignedInPagesTest < ActionDispatch::IntegrationTest
  setup { Rails.cache.clear }

  test "/session/check answers yes only to the caller's own live session for that member" do
    editor = members(:editor)
    sign_in_as editor

    get check_session_path, params: { member: editor.id }
    assert_response :success
    assert_equal "text/plain", response.media_type
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal "yes", response.body
  end

  test "/session/check answers no identically for missing, malformed, unknown, other or signed-out callers" do
    editor = members(:editor)
    owner = members(:owner)
    sign_in_as editor

    [
      {},
      { member: "" },
      { member: "not-a-number" },
      { member: [ editor.id.to_s ] },
      { member: { id: editor.id.to_s } },
      { member: "999999999" },
      { member: owner.id.to_s }
    ].each do |params|
      get check_session_path, params: params
      assert_response :success, "expected 200 for #{params.inspect}"
      assert_equal "text/plain", response.media_type
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_equal "no", response.body, "expected no for #{params.inspect}"
    end

    # Signed out (no cookie)
    sign_out
    get check_session_path, params: { member: editor.id }
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal "no", response.body

    # Deleted session
    sign_in_as editor
    editor.sessions.delete_all
    get check_session_path, params: { member: editor.id }
    assert_response :success
    assert_equal "no", response.body

    # Expired session
    sign_in_as editor
    travel Session::IDLE_LIMIT + 1.minute do
      get check_session_path, params: { member: editor.id }
      assert_response :success
      assert_equal "no", response.body
    end

    # Deactivated member
    sign_in_as editor
    editor.deactivate
    get check_session_path, params: { member: editor.id }
    assert_response :success
    assert_equal "no", response.body
  end

  test "/session/check does not renew the session" do
    editor = members(:editor)
    sign_in_as editor
    session = editor.sessions.sole
    before = session.last_active_at

    travel Session::TOUCH_EVERY + 10.minutes do
      get check_session_path, params: { member: editor.id }
      assert_equal "yes", response.body
      assert_equal before, session.reload.last_active_at
      assert_not_includes Array(response.headers["Set-Cookie"]).join, "datum_sign_in="
    end
  end

  test "X-Signed-In-As names the member on no-store signed-in answers and nobody when signed out" do
    editor = members(:editor)
    get new_session_path
    assert_response :success
    assert_equal "nobody", response.headers["X-Signed-In-As"]
    assert_select "meta[name=signed-in-as]", false
    assert_select "meta[name=just-signed-out]", false

    sign_in_as editor
    get page_path(pages(:handbook))
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal editor.id.to_s, response.headers["X-Signed-In-As"]
    assert_select "meta[name=signed-in-as][content='#{editor.id}'][data-check='#{check_session_path}'][data-sign-in='#{new_session_path}']"
    # The meta tag must precede the inline putAway script so back_forward sees it immediately.
    assert_operator response.body.index('name="signed-in-as"'), :<, response.body.index("window.putAway")

    delete session_path
    assert_redirected_to new_session_path
    assert_equal "nobody", response.headers["X-Signed-In-As"]
    follow_redirect!
    assert_select "meta[name=just-signed-out]"
  end

  test "ordinary full HTML visits are remembered for after sign-in, while frame, XHR, prefetch and stream requests are not" do
    handbook = pages(:handbook)
    editor = members(:editor)

    # Ordinary visit returns where the member was going.
    get page_path(handbook), headers: { "Accept" => "text/html,application/xhtml+xml" }
    assert_redirected_to new_session_path
    post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
    assert_redirected_to page_path(handbook)
    sign_out

    # Turbo-Frame request does not remember the frame URL.
    get search_path(frame: 1, q: "Handbook"), headers: { "Accept" => "text/html", "Turbo-Frame" => "search_results" }
    assert_redirected_to new_session_path
    post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
    assert_redirected_to root_url
    sign_out

    # XHR request does not remember.
    get page_path(handbook), headers: { "Accept" => "text/html" }, xhr: true
    assert_redirected_to new_session_path
    post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
    assert_redirected_to root_url
    sign_out

    # Prefetch requests do not remember.
    %w[Sec-Purpose X-Sec-Purpose].each do |header|
      get page_path(handbook), headers: { "Accept" => "text/html", header => "prefetch" }
      assert_redirected_to new_session_path
      post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
      assert_redirected_to root_url
      sign_out
    end

    # Turbo-stream Accept does not remember.
    get page_path(handbook), headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_redirected_to new_session_path
    post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
    assert_redirected_to root_url
  end

  test "a signed-out GET with Accept */* still returns to that page after sign-in, even with /session/check and a frame request in between" do
    handbook = pages(:handbook)
    editor = members(:editor)

    get page_path(handbook), headers: { "Accept" => "*/*" }
    assert_redirected_to new_session_path

    # Neither /session/check nor a Turbo-Frame request in between may overwrite the return address.
    get check_session_path, params: { member: editor.id }
    assert_response :success
    get search_path(frame: 1, q: "Handbook"), headers: { "Accept" => "text/html", "Turbo-Frame" => "search_results" }
    assert_redirected_to new_session_path

    post session_path, params: { email: editor.email, password: SessionTestHelper::PASSWORD }
    assert_redirected_to page_path(handbook)
  end

  test "after_authentication_url only ever redirects to a path on this site" do
    controller = SessionsController.new
    assert controller.send(:safe_return_path?, "/pages/1")
    assert controller.send(:safe_return_path?, "/pages/1?tab=comments")
    assert_not controller.send(:safe_return_path?, "https://evil.example/pages/1")
    assert_not controller.send(:safe_return_path?, "http://evil.example/")
    assert_not controller.send(:safe_return_path?, "//evil.example/pages/1")
    assert_not controller.send(:safe_return_path?, "/\\evil.example/pages/1")
    assert_not controller.send(:safe_return_path?, "evil.example")
    assert_not controller.send(:safe_return_path?, nil)
  end
end

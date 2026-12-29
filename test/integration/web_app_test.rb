require "test_helper"

# M14: what makes datum installable. The manifest, the service worker and the
# offline page are served signed out, with the right types, and nothing the
# service worker keeps belongs to a member.
class WebAppTest < ActionDispatch::IntegrationTest
  test "the manifest is served signed out as a web app manifest, with the name, the tokens' colors and icons that exist" do
    get "/manifest.webmanifest"
    assert_response :success
    assert_equal "application/manifest+json", response.media_type
    manifest = JSON.parse(response.body)
    assert_equal [ "datum", "/", "standalone" ], manifest.values_at("name", "start_url", "display")
    assert_equal Tokens.color("surface-100"), manifest["theme_color"]
    assert_match(/\A#\h{6}\z/, manifest["background_color"])
    assert_includes manifest["icons"].map { it["purpose"] }, "maskable"
    manifest["icons"].each do |icon|
      assert Rails.public_path.join(icon["src"].delete_prefix("/")).file?, "#{icon["src"]} is missing"
    end
    assert_includes manifest["icons"].map { it["sizes"] }, "512x512"
    assert_includes manifest["icons"].map { it["sizes"] }, "192x192"
  end

  test "the service worker is JavaScript from the root, never kept by the browser's cache, and keeps only the offline page and its files" do
    get "/service-worker.js"
    assert_response :success
    assert_equal "text/javascript", response.media_type
    assert_equal "no-cache", response.headers["Cache-Control"]
    files = JSON.parse(response.body[/OFFLINE_FILES = (\[.*?\])/, 1])
    assert_includes files, "/offline"
    files.each { assert_match %r{\A(/offline|/assets/[\w.-]+\.css|/icon\.svg)\z}, it }
    assert_no_match(/cache\.put|\.put\(/, response.body, "the service worker stores answers as they pass")
  end

  test "the offline page is the same for everyone: no session, no CSRF token" do
    sign_in_as members(:editor)
    get "/offline"
    assert_response :success
    assert_select "h1", "You are offline"
    assert_select "meta[name=csrf-token]", 0
    assert_no_match members(:editor).email, response.body
    assert_nil response.cookies["datum_sign_in"]
    assert_nil response.cookies["datum_session_id"]
    assert_nil response.cookies["session_id"]
  end

  test "every page names the manifest and a theme color for light and dark, from the tokens" do
    get new_session_path
    assert_select "link[rel=manifest][href='/manifest.webmanifest']"
    assert_select "meta[name=theme-color][media='(prefers-color-scheme: light)'][content=?]", Tokens.color("surface-100", :light)
    assert_select "meta[name=theme-color][media='(prefers-color-scheme: dark)'][content=?]", Tokens.color("surface-100", :dark)
    assert_select "meta[name=viewport][content*='viewport-fit=cover']"
  end
end

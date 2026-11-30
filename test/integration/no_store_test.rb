require "test_helper"

# M14: nothing sent to a signed-in member is kept by the browser, so on a
# shared phone the back button after signing out asks the server again.
# What is the same for everyone (public links and forms, the web app's
# files) caches as before.
class NoStoreTest < ActionDispatch::IntegrationTest
  test "a member's pages and JSON are sent no-store" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    rule = create_rule(jobs.table, trigger: "created", action: "set_field", set_field: jobs.price.key, set_value: "1") # M12
    [ root_path, page_path(pages(:handbook)), page_path(jobs.table), "/pages/#{jobs.table.id}/rows.json", notifications_path,
      page_rules_path(jobs.table), page_rule_path(jobs.table, rule) ].each do |path|
      get path
      assert_response :success, path
      assert_equal "no-store", response.headers["Cache-Control"], path
    end
  end

  test "public links, public forms and the web app's files keep their caching" do
    jobs = create_jobs_table
    sign_in_as members(:owner)
    post page_public_link_path(pages(:handbook))
    token = Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
    form = Views::Edit.new(members(:owner), jobs.table).create("layout" => "form", "name" => "Requests").view
    form_token = Views::Edit.new(members(:owner), jobs.table).switch_on_form_link(form)
    sign_out

    [ public_link_page_path(token: token), public_form_path(token: form_token), new_session_path ].each do |path|
      get path
      assert_response :success, path
      assert_no_match(/no-store/, response.headers["Cache-Control"].to_s, path)
    end
    get "/manifest.webmanifest"
    assert_match(/public/, response.headers["Cache-Control"])
  end
end

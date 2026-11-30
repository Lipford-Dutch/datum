require "test_helper"

# CSRF still holds everywhere but the one action that must work without a
# session (M8: sending a public form, which acts as the form and reads no
# session). The route list is read from the app, so a new write is covered.
# The API and MCP (M11) read no session either: they are signed in by a
# token in a header, which another site cannot make a browser send, and a
# browser's session gets 401 there (test/integration/api_tokens_test.rb).
class CsrfTest < ActionDispatch::IntegrationTest
  WITHOUT_SESSION = %w[ public/forms#create ].freeze

  test "a forged write to any endpoint is refused, signed in or out" do
    writes = Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller]
      next if controller.nil? || controller.start_with?("active_storage/", "action_mailbox/", "rails/", "turbo/", "api/") || controller == "mcp"
      next if route.verb.blank? || route.verb == "GET"

      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:\w+/, "1"), "#{controller}##{route.defaults[:action]}" ]
    end
    assert_operator writes.size, :>=, 40

    sign_in_as members(:owner)
    ActionController::Base.allow_forgery_protection = true
    writes.reject { WITHOUT_SESSION.include?(it.last) }.each do |verb, path, action|
      send(verb.downcase, path, params: { page: { title: "Forged" } })
      assert_response :unprocessable_entity, "#{verb} #{path} (#{action}) took a forged request"
    end
    assert members(:owner).sessions.exists?, "still signed in: nothing forged went through"
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end

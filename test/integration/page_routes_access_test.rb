require "test_helper"

# Every route for pages goes through the one access check. The route list is
# read from the app, so a new route or controller is covered (or fails here)
# without editing this test.
class PageRoutesAccessTest < ActionDispatch::IntegrationTest
  PAGE_CONTROLLERS = %w[ home pages pages/trees pages/children pages/bodies pages/moves trashes trash/pages trash/restorations ].freeze
  OTHER_CONTROLLERS = %w[ setups sessions joins password_resets members members/invites members/deactivations
    members/reset_links accounts accounts/passwords rails/health ].freeze
  TRASH_CONTROLLERS = %w[ trash/pages trash/restorations ].freeze
  LISTINGS = %w[ home#show pages/trees#show pages/children#index trashes#show ].freeze

  setup do
    @route_list = Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller]
      next if controller.nil? || controller.start_with?("active_storage/", "action_mailbox/", "rails/conductor", "turbo/")
      next if route.verb.blank?

      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)"), controller, "#{controller}##{route.defaults[:action]}" ]
    end
  end

  test "every route belongs to a page controller or to a known other one" do
    unknown = @route_list.map { it[2] }.uniq - PAGE_CONTROLLERS - OTHER_CONTROLLERS
    assert_empty unknown, "classify these controllers in this test"
    assert_operator page_routes.size, :>=, 17
  end

  test "every page route asks Access" do
    sign_in_as members(:owner)
    page_routes.each do |verb, path, controller, action|
      target = TRASH_CONTROLLERS.include?(controller) ? pages(:old_notes) : pages(:handbook)
      checks = 0
      counter = ->(*) { checks += 1 }
      Page.transaction(requires_new: true) do
        ActiveSupport::Notifications.subscribed(counter, "check.access") do
          request_route(verb, path, target, params: { page: { title: "Renamed", body: "<p>Mine</p>", body_version: 0 }, parent_id: "" })
        end
        raise ActiveRecord::Rollback
      end

      assert_operator checks, :>, 0, "#{verb} #{path} (#{action}) did not ask Access"
      assert_operator response.status, :<, 500, "#{verb} #{path}"
    end
  end

  test "a page the member may not see answers 404 on every route, and nothing answers 403" do
    sign_in_as members(:editor)
    page_routes.each do |verb, path, controller, action|
      # Outside the trash, a trashed page is hidden; in the trash, a live one is.
      hidden = TRASH_CONTROLLERS.include?(controller) ? pages(:handbook) : pages(:old_notes)
      request_route(verb, path, hidden, params: { page: { title: "Renamed", body: "<p>Mine</p>", body_version: 0 }, parent_id: hidden.id })

      if LISTINGS.include?(action) && !path.include?(":page_id")
        assert_response :success, "#{verb} #{path}"
        assert_no_match "Old notes", response.body.sub(/<title>.*<\/title>/, "") unless controller == "trashes"
      elsif action == "trashes#destroy"
        assert_response :not_found, "owners only"
      elsif action == "pages#create"
        assert_response :not_found, "#{verb} #{path} into a trashed parent"
      else
        assert_response :not_found, "#{verb} #{path}"
      end
    end
    assert_equal "Handbook", pages(:handbook).reload.title
    assert_equal "Old notes", pages(:old_notes).reload.title
  end

  test "a viewer can read every page route and gets 404 on every write" do
    sign_in_as members(:viewer)
    page_routes.each do |verb, path, controller, action|
      target = TRASH_CONTROLLERS.include?(controller) ? pages(:old_notes) : pages(:handbook)
      request_route(verb, path, target, params: { page: { title: "Renamed", body: "<p>Mine</p>", body_version: 0 }, parent_id: "" })

      if verb == "GET" && action != "pages/moves#edit"
        assert_response :success, "#{verb} #{path}"
      else
        assert_response :not_found, "#{verb} #{path}"
      end
    end
    assert_equal "Handbook", pages(:handbook).reload.title
    assert Page.exists?(pages(:old_notes).id)
  end

  test "signed out, every page route sends the visitor to sign in" do
    page_routes.each do |verb, path, _controller, _action|
      request_route(verb, path, pages(:handbook))
      assert_redirected_to new_session_url, "#{verb} #{path}"
    end
  end

  private
    def page_routes
      @route_list.select { PAGE_CONTROLLERS.include?(it[2]) }
    end

    def request_route(verb, path, page, params: {})
      send(verb.downcase, path.sub(":page_id", page.id.to_s).sub(":id", page.id.to_s), params: params)
    end
end

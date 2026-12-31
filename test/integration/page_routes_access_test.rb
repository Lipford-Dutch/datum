require "test_helper"

# Every route for pages goes through the one access check. The route list is
# read from the app, so a new route or controller is covered (or fails here)
# without editing this test.
class PageRoutesAccessTest < ActionDispatch::IntegrationTest
  PAGE_CONTROLLERS = %w[ home pages pages/trees pages/children pages/bodies pages/moves pages/duplicates trashes trash/pages trash/restorations
    tables pages/fields pages/fields/retypes pages/fields/moves pages/rows pages/values
    pages/sharings pages/shares pages/public_links pages/shared_with_you
    pages/comments pages/activities pages/mentions pages/attachables
    pages/views pages/views/duplicates pages/views/moves pages/cells pages/fields/choices pages/clears pages/bulk_actions pages/tasks pages/tasks/resumptions
    pages/embeds pages/views/submissions pages/views/form_links pages/views/public_links
    pages/fields/link_rows pages/formulas
    pages/views/boards pages/views/calendars pages/views/exports
    pages/rules pages/rules/switches pages/rules/holds pages/rules/runs ].freeze
  # Signed out, through a public link's token; never a member's controls.
  # #103: a view's link opens its view and the rows it keeps.
  PUBLIC_CONTROLLERS = %w[ public/pages public/files public/views public/views/rows ].freeze
  # Signed out, through a form's public link (M8): test/integration/public_form_test.rb.
  PUBLIC_FORM_CONTROLLERS = %w[ public/forms ].freeze
  OTHER_CONTROLLERS = %w[ setups sessions joins password_resets members members/invites members/deactivations
    members/reset_links members/removals accounts accounts/passwords rails/health
    notifications notifications/bells notifications/readings workspaces
    accounts/agents accounts/agents/deactivations accounts/agents/tokens webhooks webhooks/resends
    pwa imports imports/starts imports/cancellations imports/reports exports exports/downloads searches demos discovery attached_files ].freeze # M14: the manifest, service worker and offline page, the same for everyone (web_app_test.rb); M15: the sample workspace, owners only (demos_controller_test.rb); v0.2.0: public zero-PII discovery; attached_files: a file by its signed id, through Access (attachment_addresses_test.rb)
  # M11: signed in by an agent's token, never a session: test/integration/api_routes_access_test.rb.
  TOKEN_CONTROLLERS = %w[ api/v1/pages api/v1/pages/bodies api/v1/tables api/v1/tables/duplicates api/v1/fields api/v1/rows api/v1/rows/batches api/v1/comments api/v1/searches mcp
    api/v1/views api/v1/views/boards api/v1/views/calendars api/v1/views/exports api/v1/views/form_links api/v1/views/rows api/v1/me api/v1/views/public_links
    api/v1/rules api/v1/rules/switches api/v1/members api/v1/webhooks api/v1/webhooks/pings api/v1/events api/v1/skills api/v1/openapis api/v1/tasks ].freeze
  TRASH_CONTROLLERS = %w[ trash/pages trash/restorations ].freeze
  TABLE_CONTROLLERS = %w[ pages/duplicates pages/fields pages/fields/retypes pages/fields/moves pages/rows
    pages/views pages/views/duplicates pages/views/moves pages/cells pages/fields/choices pages/clears pages/bulk_actions pages/tasks pages/tasks/resumptions
    pages/views/submissions pages/views/form_links pages/views/public_links
    pages/fields/link_rows pages/formulas
    pages/views/boards pages/views/calendars pages/views/exports
    pages/rules pages/rules/switches pages/rules/holds pages/rules/runs ].freeze
  ROW_CONTROLLERS = %w[ pages/values ].freeze
  LISTINGS = %w[ home#show pages/trees#show pages/children#index trashes#show pages/shared_with_you#index ].freeze
  # Screens only an editor opens; a viewer gets 404 on them as on a write.
  EDIT_SCREENS = %w[ trashes#show pages/moves#edit pages/fields#new pages/fields#edit pages/fields/retypes#edit pages/sharings#show pages/embeds#index
    pages/rules#index pages/rules#show ].freeze
  # A viewer may comment: commenting is not editing (M10).
  VIEWER_WRITES = %w[ pages/comments#create ].freeze
  # Name a comment, and the page's id names none: 404 for anyone.
  # The rows a link field can name: Price is not a link field, so 404 for anyone (M6).
  COMMENT_SCREENS = %w[ pages/comments#show pages/comments#edit pages/fields/link_rows#index ].freeze
  # For a browser, the rows' JSON endpoint sends it to the table page.
  REDIRECTS = %w[ pages/rows#index ].freeze

  PARAMS = { page: { title: "Renamed", body: "<p>Mine</p>", body_version: 0 }, parent_id: "",
             field: { name: "Renamed" }, values: { "f0" => "x" }, type: "text", comment: { body: "<p>Hello</p>" } }.freeze

  setup do
    @jobs = create_jobs_table
    # A board and a calendar for their own routes (M7); the calendar's date field makes a fourth field.
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @views = { "pages/views/boards" => edit.create("layout" => "board").view,
               "pages/views/calendars" => edit.create("layout" => "calendar", "date_field" => add_field(@jobs.table, "Due", "date").key).view }
    @rule = create_rule(@jobs.table, trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "1") # M12
    @task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: [], options: { "keys" => [] }, state: "done")
    @route_list = Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller]
      next if controller.nil? || controller.start_with?("active_storage/", "action_mailbox/", "rails/conductor", "turbo/")
      next if route.verb.blank?

      [ route.verb, route.path.spec.to_s.delete_suffix("(.:format)"), controller, "#{controller}##{route.defaults[:action]}" ]
    end
  end

  test "every route belongs to a page controller or to a known other one" do
    unknown = @route_list.map { it[2] }.uniq - PAGE_CONTROLLERS - PUBLIC_CONTROLLERS - PUBLIC_FORM_CONTROLLERS - OTHER_CONTROLLERS - TOKEN_CONTROLLERS
    assert_empty unknown, "classify these controllers in this test"
    assert_operator page_routes.size, :>=, 36
  end

  test "every page route asks Access" do
    sign_in_as members(:owner)
    page_routes.each do |verb, path, controller, action|
      checks = 0
      counter = ->(*) { checks += 1 }
      Page.transaction(requires_new: true) do
        ActiveSupport::Notifications.subscribed(counter, "check.access") do
          request_route(verb, path, target_for(controller), params: PARAMS, controller: controller)
        end
        raise ActiveRecord::Rollback
      end

      assert_operator checks, :>, 0, "#{verb} #{path} (#{action}) did not ask Access"
      assert_operator response.status, :<, 500, "#{verb} #{path}"
    end
  end

  test "a page the member may not see answers 404 on every route, and nothing answers 403" do
    @jobs.table.trash
    sign_in_as members(:editor)
    page_routes.each do |verb, path, controller, action|
      # Outside the trash, a trashed page is hidden; in the trash, a live one is.
      hidden =
        if TRASH_CONTROLLERS.include?(controller) then pages(:handbook)
        elsif TABLE_CONTROLLERS.include?(controller) then @jobs.table
        elsif ROW_CONTROLLERS.include?(controller) then @jobs.roof
        else pages(:old_notes)
        end
      if action == "trashes#destroy" # editors empty what they may (#54): done, then undone, so later routes keep their pages
        Page.transaction(requires_new: true) do
          request_route(verb, path, hidden, params: PARAMS.merge(parent_id: hidden.id))
          assert_redirected_to trash_path
          raise ActiveRecord::Rollback
        end
        next
      end
      request_route(verb, path, hidden, params: PARAMS.merge(parent_id: hidden.id))

      if LISTINGS.include?(action) && !path.include?(":page_id")
        assert_response :success, "#{verb} #{path}"
        assert_no_match "Old notes", response.body.sub(/<title>.*<\/title>/, "") unless controller == "trashes"
      else
        assert_response :not_found, "#{verb} #{path}"
      end
    end
    assert_equal "Handbook", pages(:handbook).reload.title
    assert_equal "Old notes", pages(:old_notes).reload.title
    assert_equal "Price", @jobs.price.reload.name
  end

  test "a viewer can read every page route and gets 404 on every write" do
    sign_in_as members(:viewer)
    page_routes.each do |verb, path, controller, action|
      request_route(verb, path, target_for(controller), params: PARAMS, controller: controller)

      if (verb == "GET" && REDIRECTS.include?(action)) || VIEWER_WRITES.include?(action)
        assert_response :redirect, "#{verb} #{path}"
      elsif verb == "GET" && !EDIT_SCREENS.include?(action) && !COMMENT_SCREENS.include?(action)
        assert_response :success, "#{verb} #{path}"
      else
        assert_response :not_found, "#{verb} #{path}"
      end
    end
    assert_equal "Handbook", pages(:handbook).reload.title
    assert Page.exists?(pages(:old_notes).id)
    assert_equal "Price", @jobs.price.reload.name
    assert_equal 4, @jobs.table.fields.count
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "signed out, every page route sends the visitor to sign in" do
    page_routes.each do |verb, path, controller, _action|
      request_route(verb, path, target_for(controller))
      assert_redirected_to new_session_url, "#{verb} #{path}"
    end
  end

  test "every public route asks Access and answers 404 without a link that reaches the page" do
    other = Sharing.new(members(:owner), pages(:projects)).create_link
    public_routes = @route_list.select { PUBLIC_CONTROLLERS.include?(it[2]) }
    assert_operator public_routes.size, :>=, 3

    [ nil, "not-a-token", other.token ].each do |token|
      public_routes.each do |verb, path, _controller, action|
        checks = 0
        ActiveSupport::Notifications.subscribed(->(*) { checks += 1 }, "check.access") do
          send(verb.downcase, path.sub(":id", pages(:handbook).id.to_s), params: { token: token }.compact)
        end
        # The link's own page opens at /public; Handbook is not under it.
        expected = token == other.token && !path.include?(":id") ? :success : :not_found
        assert_response expected, "#{verb} #{path} with #{token.inspect}"
        assert_operator checks, :>, 0, "#{action} did not ask Access" if token && path.include?(":id")
      end
    end
  end

  private
    def page_routes
      @route_list.select { PAGE_CONTROLLERS.include?(it[2]) }
    end

    def target_for(controller)
      if TRASH_CONTROLLERS.include?(controller) then pages(:old_notes)
      elsif TABLE_CONTROLLERS.include?(controller) then @jobs.table
      elsif ROW_CONTROLLERS.include?(controller) then @jobs.roof
      else pages(:handbook)
      end
    end

    # A field, view or task route names one of the table's; any other id is the page's.
    def request_route(verb, path, page, params: {}, controller: nil)
      field = @jobs.price.id.to_s
      view = (@views[controller] || @jobs.table.default_view).id.to_s
      task = @task.id.to_s
      rule = @rule.id.to_s
      path = path.sub(":page_id", page.id.to_s).sub(":field_id", field).sub(":view_id", view).sub(":task_id", task).sub(":rule_id", rule)
      id = { "/fields/" => field, "/views/" => view, "/tasks/" => task, "/rules/" => rule }.find { |part, _| path.include?(part) }&.last
      path = path.sub(":id", id || page.id.to_s)
      send(verb.downcase, path, params: params)
    end
end

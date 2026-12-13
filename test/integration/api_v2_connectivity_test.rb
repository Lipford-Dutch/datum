require "test_helper"

# v0.2.0 AI-forward connectivity (#74): onboarding snippets, IETF rate-limit
# headers, structured error codes, page body editing, zero-PII discovery,
# Access-scoped skill.md, OpenAPI 3.1 route coverage, pull events feed,
# batch rows, rules, members, webhooks & private CIDR allowlist.
class ApiV2ConnectivityTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table(title: "Orders")
    @agent, @token = create_agent(members(:editor), name: "Sync bot")
    @owner_agent, @owner_token = create_agent(members(:owner), name: "Owner bot", role: "owner")
    @page = Page.add(created_by: members(:editor), title: "Shop notes")
  end

  test "agent token reveal shows copy-paste onboarding snippets with zero inline script tags" do
    sign_in_as members(:editor)
    post account_agent_tokens_path(@agent), params: { token: { name: "Claude" } }
    assert_redirected_to account_agents_path
    follow_redirect!
    assert_response :success
    assert_includes response.body, "claude mcp add --transport http datum"
    assert_includes response.body, "mcpServers"
    assert_includes response.body, "bin/datum auth login"
    assert_includes response.body, "/api/v1/skill.md"
    assert_select ".link-box script", count: 0
  end

  test "IETF RateLimit headers and structured error code and retryable flags on API and MCP" do
    api(:get, "/api/v1/pages", token: @token)
    assert_response :success
    assert_equal Datum.api_rate_limit.to_s, response.headers["RateLimit-Limit"]
    assert_operator response.headers["RateLimit-Remaining"].to_i, :>=, 0
    assert_includes 1..60, response.headers["RateLimit-Reset"].to_i

    api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "ping" })
    assert_response :success
    assert_equal Datum.api_rate_limit.to_s, response.headers["RateLimit-Limit"]
    assert response.headers["RateLimit-Remaining"].present?
    assert response.headers["RateLimit-Reset"].present?

    not_found = api(:get, "/api/v1/pages/999999", token: @token)
    assert_response :not_found
    assert_equal "not_found", not_found.dig("error", "code")
    assert_equal false, not_found.dig("error", "retryable")

    bad = api(:post, "/api/v1/tables/#{@jobs.table.id}/rows", token: @token, params: { values: { "Price" => "nope" } })
    assert_response :unprocessable_entity
    assert_equal "validation_error", bad.dig("error", "code")
    assert_equal false, bad.dig("error", "retryable")

    unauth = api(:get, "/api/v1/pages", token: nil)
    assert_response :unauthorized
    assert_equal "unauthorized", unauth.dig("error", "code")
    assert_equal false, unauth.dig("error", "retryable")
  end

  test "page body editing via PUT /body and PATCH /pages/:id with Markdown, sanitization, and 409 optimistic lock" do
    res = api(:put, "/api/v1/pages/#{@page.id}/body", token: @token,
      params: { markdown: "# Plan\n\n- **First** item\n- [Link](https://example.com)\n- [Bad](javascript:alert(1))", body_version: 0 })
    assert_response :success
    assert_equal 1, res.dig("data", "body_version")
    html = res.dig("data", "body", "html")
    assert_includes html, "<h1>Plan</h1>"
    assert_includes html, "<strong>First</strong>"
    assert_includes html, 'href="https://example.com"'
    assert_no_match(/javascript:/i, html)

    # Stale body_version -> 409 Conflict with retryable: true
    stale = api(:put, "/api/v1/pages/#{@page.id}/body", token: @token, params: { markdown: "Stale write", body_version: 0 })
    assert_response :conflict
    assert_equal "conflict", stale.dig("error", "code")
    assert_equal true, stale.dig("error", "retryable")

    # Sanitized HTML via PATCH /api/v1/pages/:id
    patched = api(:patch, "/api/v1/pages/#{@page.id}", token: @token,
      params: { body: { html: '<p>Hello</p><script>alert("xss")</script><img src=x onerror=alert(1)>' }, body_version: 1 })
    assert_response :success
    assert_equal 2, patched.dig("data", "body_version")
    assert_includes patched.dig("data", "body", "html"), "<p>Hello</p>"
    assert_no_match(/<script|onerror/i, patched.dig("data", "body", "html"))
  end

  test "public zero-PII discovery endpoints (/llms.txt and /.well-known/datum.json) and DATUM_DISCOVERY toggle" do
    secret_page = Page.add(created_by: members(:owner), title: "Top Secret Strategy")

    get "/llms.txt"
    assert_response :success
    assert_equal "text/plain", response.media_type
    assert_includes response.body, "/api/v1/skill.md"
    assert_includes response.body, "/mcp"
    assert_no_match "Top Secret Strategy", response.body
    assert_no_match members(:owner).email, response.body
    assert_no_match "Orders", response.body

    get "/.well-known/datum.json"
    assert_response :success
    assert_equal "application/json", response.media_type
    meta = response.parsed_body
    assert_equal "datum", meta["service"]
    assert_equal Datum::VERSION, meta["version"]
    assert_includes meta.dig("endpoints", "skill"), "/api/v1/skill.md"
    assert_includes meta.dig("endpoints", "openapi"), "/api/v1/openapi.json"
    assert_no_match secret_page.title, response.body

    ENV["DATUM_DISCOVERY"] = "0"
    get "/llms.txt"
    assert_response :not_found
    get "/.well-known/datum.json"
    assert_response :not_found
  ensure
    ENV.delete("DATUM_DISCOVERY")
  end

  test "authenticated skill.md is Access-scoped and openapi.json covers 100% of /api/v1 routes" do
    restricted = Page.add_table(created_by: members(:owner), title: "Payroll")
    Sharing.new(members(:owner), restricted).restrict

    api(:get, "/api/v1/skill.md", token: @token)
    assert_response :success
    assert_equal "text/markdown", response.media_type
    assert_includes response.body, "Orders"
    assert_includes response.body, "Price"
    assert_no_match "Payroll", response.body
    assert_no_match members(:editor).email, response.body

    doc = api(:get, "/api/v1/openapi.json", token: @token)
    assert_response :success
    assert_equal "3.1.0", doc["openapi"]
    assert doc.dig("components", "securitySchemes", "bearerAuth").present?

    # Automated route-coverage check: every /api/v1/* route must appear in OpenAPI paths.
    expected_ops = Rails.application.routes.routes.filter_map do |route|
      next unless route.defaults[:controller].to_s.start_with?("api/")
      next if route.verb.to_s.empty?

      oa_path = route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:(\w+)/, '{\1}')
      "#{route.verb.downcase} #{oa_path}"
    end
    actual_ops = doc["paths"].flat_map { |path, ops| ops.keys.map { |m| "#{m} #{path}" } }
    assert_equal expected_ops.sort, actual_ops.sort, "OpenAPI 3.1 schema must cover every /api/v1 route"
  end

  test "pull event feed records mutations transactionally, filters by Access, and prunes after 30 days" do
    start_cursor = Event.maximum(:id) || 0
    restricted_table = Page.add_table(created_by: members(:owner), title: "Secret")
    Sharing.new(members(:owner), restricted_table).restrict
    Rows::Write.new(members(:owner)).create(restricted_table, { restricted_table.primary_field.key => "Hidden row" })

    created = api(:post, "/api/v1/tables/#{@jobs.table.id}/rows", token: @token, params: { values: { "Name" => "Patio", "Price" => 500 } })
    assert_response :created
    row_id = created.dig("data", "id")

    api(:put, "/api/v1/pages/#{@page.id}/body", token: @token, params: { markdown: "Updated body" })
    assert_response :success

    api(:post, "/api/v1/pages/#{row_id}/comments", token: @token, params: { text: "Looks good" })
    assert_response :created

    api(:post, "/api/v1/tables/#{@jobs.table.id}/fields", token: @token, params: { name: "Notes", type: "text" })
    assert_response :created

    feed = api(:get, "/api/v1/events", token: @token, params: { after: start_cursor })
    assert_response :success
    kinds = feed["data"].map { it["kind"] }
    assert_includes kinds, "row.created"
    assert_includes kinds, "page.body_updated"
    assert_includes kinds, "comment.created"
    assert_includes kinds, "field.created"
    assert_not_includes feed["data"].map { it["table_id"] }, restricted_table.id
    assert_operator feed["next_after"], :>, start_cursor

    # Polling again with next_after returns no duplicates.
    again = api(:get, "/api/v1/events", token: @token, params: { after: feed["next_after"] })
    assert_equal [], again["data"]

    # PruneOldEventsJob deletes events older than 30 days.
    old = Event.create!(kind: "page.body_updated", page_id: @page.id, created_at: 31.days.ago)
    PruneOldEventsJob.perform_now
    assert_not Event.exists?(old.id)
  end

  test "batch rows, rules CRUD/switch, members (no emails), webhooks CRUD/ping, and private CIDR allowlist" do
    # Batch rows
    batch = api(:post, "/api/v1/tables/#{@jobs.table.id}/rows/batch", token: @token,
      params: {
        rows: [ { id: @jobs.roof.id, values: { "Price" => 1500 } } ],
        add: [ { values: { "Name" => "Shed", "Price" => 900 } } ]
      })
    assert_response :success
    assert_equal 3, batch.dig("data", "saved")
    assert_equal 1, batch.dig("data", "rows").size
    assert_equal 1, batch.dig("data", "added").size

    # Members (never exposes email)
    members_res = api(:get, "/api/v1/members", token: @token)
    assert_response :success
    assert_operator members_res["data"].size, :>=, 2
    members_res["data"].each do |m|
      assert_not m.key?("email")
      assert m["name"].present?
      assert m["role"].present?
    end

    # Rules CRUD + switch
    created_rule = api(:post, "/api/v1/tables/#{@jobs.table.id}/rules", token: @token,
      params: { trigger: "created", action: "set_field", set_field: "Status", set_value: "Done" })
    assert_response :created
    rule_id = created_rule.dig("data", "id")

    switched = api(:patch, "/api/v1/rules/#{rule_id}/switch", token: @token, params: { enabled: false })
    assert_response :success
    assert_equal false, switched.dig("data", "enabled")

    api(:delete, "/api/v1/rules/#{rule_id}", token: @token)
    assert_response :success

    # Webhooks + DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS
    old_resolver = Webhooks::Address.resolver
    begin
      Webhooks::Address.resolver = ->(_host) { [ "100.64.1.25" ] }
      # Default strict SSRF block rejects 100.64.1.25
      assert_raises(Webhooks::Address::Refused) { Webhooks::Address.check("https://tailscale.internal/hook") }

      # Explicit CIDR allowlist permits 100.64.0.0/10
      ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"] = "100.64.0.0/10"
      uri, addr = Webhooks::Address.check("https://tailscale.internal/hook")
      assert_equal "100.64.1.25", addr
      assert_equal "tailscale.internal", uri.hostname

      # Link-local metadata IP is ALWAYS refused even if listed in allowlist!
      ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"] = "100.64.0.0/10,169.254.0.0/16"
      Webhooks::Address.resolver = ->(_host) { [ "169.254.169.254" ] }
      assert_raises(Webhooks::Address::Refused) { Webhooks::Address.check("http://metadata.internal/latest") }
    ensure
      ENV.delete("DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS")
      Webhooks::Address.resolver = old_resolver
    end
  end

  test "an editor cannot repoint an owner's webhook, and whoever changes a webhook's settings becomes its maker" do
    old_resolver = Webhooks::Address.resolver
    Webhooks::Address.resolver = ->(_host) { [ "93.184.216.34" ] }
    owners = Webhook.create!(created_by: members(:owner), url: "https://example.com/owner")
    api(:patch, "/api/v1/webhooks/#{owners.id}", token: @token, params: { url: "https://attacker.example/steal" })
    assert_response :unprocessable_entity
    api(:patch, "/api/v1/webhooks/#{owners.id}", token: @token, params: { events: [ "row.created" ] })
    assert_response :unprocessable_entity
    assert_equal [ "https://example.com/owner", members(:owner) ], owners.reload.then { [ it.url, it.created_by ] }
    # Switching on or off stays an editor's, as in the app.
    api(:patch, "/api/v1/webhooks/#{owners.id}", token: @token, params: { enabled: false })
    assert_response :success

    editors = Webhook.create!(created_by: members(:editor), url: "https://example.com/editor")
    Webhooks::Address.resolver = ->(_host) { [ "10.0.0.5" ] }
    api(:patch, "/api/v1/webhooks/#{editors.id}", token: @owner_token, params: { url: "https://lan.internal/hook", allow_private: true })
    assert_response :success
    assert_equal [ true, @owner_agent ], editors.reload.then { [ it.allow_private?, it.created_by ] }

    Webhooks::Address.resolver = ->(_host) { [ "93.184.216.34" ] }
    mine = Webhook.create!(created_by: members(:editor), url: "https://example.com/mine")
    api(:patch, "/api/v1/webhooks/#{mine.id}", token: @token, params: { url: "https://example.com/moved" })
    assert_response :success
    assert_equal @agent, mine.reload.created_by
  ensure
    Webhooks::Address.resolver = old_resolver
  end
end

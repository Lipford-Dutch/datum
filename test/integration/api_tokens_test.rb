require "test_helper"

# Signing in to the API with a token (M11): every bad case is 401 with a
# sentence, a token never works for the web nor a session for the API, the
# token never reaches the log, and past the rate limit the answer is 429.
class ApiTokensTest < ActionDispatch::IntegrationTest
  setup do
    @agent, @token = create_agent(members(:editor))
  end

  test "no token, a bad one, a revoked one, an expired one, or one of a deactivated agent answers 401 with a sentence" do
    expired = Token.issue(@agent, name: "Soon", expires_in_days: "1").token
    revoked = Token.issue(@agent, name: "Gone").tap(&:revoke).token
    deactivated = create_agent(members(:editor), role: "viewer", name: "Old bot").then { |agent, token| agent.deactivate && token }
    orphaned = create_agent(members(:former).tap { it.update_columns(deactivated_at: nil) }, role: "viewer", name: "Orphan").last
    members(:former).update_columns(deactivated_at: Time.current)
    demoted = create_agent(members(:owner), role: "viewer", name: "Demoted").last
    Member.where(id: members(:owner).id).update_all(role: "viewer") # behind the hook's back: still refused (#54)

    travel 2.days do
      { nil => "Send an API token", "datum_notatoken" => "does not work", "nonsense" => "does not work", revoked => "does not work",
        expired => "does not work", deactivated => "does not work", orphaned => "does not work", demoted => "does not work" }.each do |token, sentence|
        body = api(:get, "/api/v1/pages", token: token)
        assert_response :unauthorized, token.inspect
        assert_equal 401, body.dig("error", "status")
        assert_match sentence, body.dig("error", "message")
        assert_equal "Bearer realm=\"datum\"", response.headers["WWW-Authenticate"]
      end
      get "/api/v1/pages", headers: { "Authorization" => "Basic #{@token}" }
      assert_response :unauthorized, "only the Bearer scheme"
    end
  end

  test "a revoked token stops at once" do
    api(:get, "/api/v1/pages", token: @token)
    assert_response :success
    @agent.tokens.first.revoke
    api(:get, "/api/v1/pages", token: @token)
    assert_response :unauthorized
  end

  test "a browser's session does not work for the API, nor a token for the web" do
    sign_in_as members(:owner)
    get "/api/v1/pages"
    assert_response :unauthorized
    post "/api/v1/pages", params: { title: "Forged" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
    sign_out

    get root_path, headers: { "Authorization" => "Bearer #{@token}" }
    assert_redirected_to new_session_path
    get page_rows_path(create_jobs_table.table, format: :json), headers: { "Authorization" => "Bearer #{@token}" }
    assert_response :unauthorized
  end

  test "the token never appears in the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    old = [ Rails.logger, ActionController::Base.logger, ActionController::API.logger, ActiveRecord::Base.logger ]
    Rails.logger = ActionController::Base.logger = ActionController::API.logger = ActiveRecord::Base.logger = logger
    api(:get, "/api/v1/pages", token: @token)
    api(:post, "/api/v1/pages", token: @token, params: { title: "Logged" })
    api(:get, "/api/v1/pages", token: "#{@token}x")
    assert_match "Api::V1::PagesController", log.string, "the requests were logged"
    assert_no_match @token, log.string
    assert_no_match Token.digest(@token), log.string
  ensure
    Rails.logger, ActionController::Base.logger, ActionController::API.logger, ActiveRecord::Base.logger = old
  end

  test "past the limit for a token the answer is 429 with Retry-After, for that token only" do
    _, other = create_agent(members(:owner), name: "Other bot")
    with_env("DATUM_API_RATE_LIMIT" => "3") do
      3.times { api(:get, "/api/v1/pages", token: @token) && assert_response(:success) }
      body = api(:get, "/api/v1/pages", token: @token)
      assert_response :too_many_requests
      assert_match "Too many requests with this token", body.dig("error", "message")
      assert_includes 1..60, response.headers["Retry-After"].to_i
      api(:post, "/mcp", token: @token, params: { jsonrpc: "2.0", id: 1, method: "ping" })
      assert_response :too_many_requests, "MCP counts against the same limit"
      api(:get, "/api/v1/pages", token: other)
      assert_response :success, "another token has its own limit"
    end
  end

  test "an agent stops at once when its person is made a viewer (#54)" do
    owner = Member.create!(name: "Pat", email: "pat@example.com", password: "correct horse battery", role: "owner")
    _, token = create_agent(owner, role: "owner", name: "Pat's bot")
    jobs = create_jobs_table

    api(:post, "/api/v1/tables/#{jobs.table.id}/rows", token: token, params: { values: { "Name" => "Before" } })
    assert_response :created
    Member.where(id: owner.id).update_all(role: "viewer") # behind the role change's back
    api(:post, "/api/v1/tables/#{jobs.table.id}/rows", token: token, params: { values: { "Name" => "After" } })
    assert_response :unauthorized, "a viewer has no agents (#54), even before the hook deactivates them"

    Member.where(id: owner.id).update_all(role: "editor")
    api(:post, "/api/v1/tables/#{jobs.table.id}/rows", token: token, params: { values: { "Name" => "After" } })
    assert_response :created
    owner.reload.change_role("viewer")
    owner.change_role("editor")
    api(:get, "/api/v1/pages", token: token)
    assert_response :unauthorized, "made a viewer, the agent is deactivated and its token revoked for good"

    owner.deactivate
    api(:get, "/api/v1/pages", token: token)
    assert_response :unauthorized
  end

  private
    def with_env(values)
      old = values.keys.to_h { [ it, ENV[it] ] }
      values.each { ENV[_1] = _2 }
      yield
    ensure
      old.each { ENV[_1] = _2 }
    end
end

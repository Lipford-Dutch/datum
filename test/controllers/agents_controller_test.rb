require "test_helper"

# The Agents screen (M11): a person adds agents of their own, sets their
# role and tokens and deactivates them; an owner sees and may deactivate
# every agent; nobody else reaches another's.
class AgentsControllerTest < ActionDispatch::IntegrationTest
  test "a person adds an agent, makes a token shown once, revokes it and deactivates the agent" do
    sign_in_as members(:editor)
    get account_path
    assert_select "a[href='#{account_agents_path}']", "Agents"
    get account_agents_path
    assert_response :success
    assert_select "select#agent_role option", count: 2, text: /Editor|Viewer/

    post account_agents_path, params: { agent: { name: "Sync bot", role: "editor" } }
    agent = Member.agents_only.find_by!(name: "Sync bot")
    assert_equal members(:editor), agent.owner

    post account_agent_tokens_path(agent), params: { token: { name: "Laptop", expires_in_days: "30" } }
    follow_redirect!
    shown = css_select(".link-box input").first["value"]
    assert shown.start_with?("datum_")
    assert_equal agent.tokens.first, Token.authenticate(shown)
    get account_agents_path
    assert_no_match shown, response.body, "a token is shown once"
    assert_match "Laptop", response.body

    delete account_agent_token_path(agent, agent.tokens.first)
    assert_nil Token.authenticate(shown)

    post account_agent_deactivation_path(agent)
    assert_not agent.reload.active?
  end

  test "an agent's role is at most its person's" do
    sign_in_as members(:editor)
    post account_agents_path, params: { agent: { name: "Boss", role: "owner" } }
    assert_redirected_to account_agents_path
    assert_match "Role can be at most editor", flash[:alert]
    assert_not Member.exists?(name: "Boss")
  end

  test "another person's agent is out of reach; an owner sees it and may only deactivate it" do
    other = Member.create!(name: "Vic Other", email: "vic@example.com", password: "correct horse battery", role: "editor")
    agent = Member.add_agent(owner: other, name: "Reader", role: "viewer")
    sign_in_as members(:editor)
    get account_agents_path
    assert_no_match "Reader", response.body
    patch account_agent_path(agent), params: { agent: { role: "viewer" } }
    assert_response :not_found
    post account_agent_tokens_path(agent), params: { token: { name: "Mine now" } }
    assert_response :not_found
    post account_agent_deactivation_path(agent)
    assert_response :not_found
    assert agent.reload.active?
    sign_out

    sign_in_as members(:owner)
    get account_agents_path
    assert_match "Reader", response.body
    assert_match "added by Vic Other", response.body
    post account_agent_tokens_path(agent), params: { token: { name: "Owner's" } }
    assert_response :not_found, "only the agent's own person makes its tokens"
    post account_agent_deactivation_path(agent)
    assert_not agent.reload.active?
  end

  test "agents are not on the members page, which shows no member without an email" do
    Member.add_agent(owner: members(:owner), name: "Sync bot", role: "viewer")
    sign_in_as members(:owner)
    get members_path
    assert_response :success
    assert_no_match "Sync bot", response.body
  end
end

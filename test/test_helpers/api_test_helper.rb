# Agents, tokens and API requests for tests (M11).
module ApiTestHelper
  # An agent of owner with a role, and a token for it: [agent, token text].
  def create_agent(owner = members(:owner), role: "editor", name: "Sync bot")
    agent = Member.add_agent(owner: owner, name: name, role: role)
    assert agent.persisted?, agent.errors.full_messages.to_sentence
    [ agent, Token.issue(agent, name: "Test").token ]
  end

  # A request to the API with the token (nil: none). JSON params go as the body.
  def api(verb, path, token:, params: nil, headers: {})
    headers = headers.merge("Authorization" => "Bearer #{token}") if token
    if params && verb != :get
      send(verb, path, params: params.to_json, headers: headers.merge("Content-Type" => "application/json"))
    else
      send(verb, path, params: params, headers: headers)
    end
    response.parsed_body
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) { include ApiTestHelper }
ActiveSupport.on_load(:active_support_test_case) { include ApiTestHelper }

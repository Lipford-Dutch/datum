require "test_helper"

# Agents (M11): members with a name, a role and an owner, no email or
# password, whose role never exceeds their owner's.
class AgentTest < ActiveSupport::TestCase
  test "an agent has no email or password and cannot sign in or keep a session" do
    agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "editor")
    assert agent.persisted?, agent.errors.full_messages.to_sentence
    assert_nil agent.email
    assert_nil agent.password_digest
    assert agent.agent?
    assert_nil Member.sign_in(email: "", password: "")

    session = agent.sessions.create!(ip_address: "1.2.3.4")
    assert_nil Session.resume(session.id), "a session for an agent never resumes"
  end

  test "an agent's role is at most its owner's" do
    refused = Member.add_agent(owner: members(:editor), name: "Boss bot", role: "owner")
    assert_not refused.persisted?
    assert_equal [ "Role can be at most editor, the role of Eddie Editor" ], refused.errors.full_messages

    agent = Member.add_agent(owner: members(:viewer), name: "Reader", role: "viewer")
    assert agent.persisted?
    assert_not agent.update(role: "editor")
  end

  test "an agent's role falls with its owner's when the owner is demoted, and stays fallen" do
    owner = Member.create!(name: "Pat", email: "pat@example.com", password: "correct horse battery", role: "owner")
    agent = Member.add_agent(owner: owner, name: "Pat's bot", role: "owner")
    assert agent.reload.owner?

    assert owner.change_role("viewer")
    agent.reload
    assert_equal "viewer", agent.role
    assert agent.viewer?
    assert_not agent.editor?

    owner.change_role("owner")
    assert_not agent.reload.editor?, "promoting the owner again does not raise the agent"
  end

  test "an agent acts with at most its owner's role even before its own is lowered" do
    owner = Member.create!(name: "Pat", email: "pat@example.com", password: "correct horse battery", role: "owner")
    agent = Member.add_agent(owner: owner, name: "Pat's bot", role: "owner")
    Member.where(id: owner.id).update_all(role: "editor") # the owner demoted behind the agent's back

    agent = Member.find(agent.id)
    assert_equal "owner", agent.role
    assert_not agent.owner?
    assert agent.editor?
  end

  test "deactivating a person deactivates their agents; an agent of a deactivated owner can do nothing" do
    agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "editor")
    members(:editor).deactivate
    assert_not agent.reload.active?
    assert agent.deactivated_at

    other = Member.add_agent(owner: members(:viewer), name: "Reader", role: "viewer")
    Member.where(id: members(:viewer).id).update_all(deactivated_at: Time.current)
    assert_not Member.find(other.id).viewer?, "an agent is active only while its owner is"
  end

  test "only a person adds agents, and only an active one" do
    agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "viewer")
    assert_not Member.add_agent(owner: agent, name: "Sub bot", role: "viewer").persisted?
    assert_not Member.add_agent(owner: members(:former), name: "Late bot", role: "viewer").persisted?
  end

  test "an owner agent does not count as the workspace's active owner" do
    agent = Member.add_agent(owner: members(:owner), name: "Owner bot", role: "owner")
    assert agent.owner?
    assert_not members(:owner).change_role("editor"), "the last person who owns the workspace stays an owner"
    assert_equal [ "The workspace needs at least one active owner" ], members(:owner).errors.full_messages
  end

  test "who may change and see an agent" do
    mine = Member.add_agent(owner: members(:editor), name: "Mine", role: "viewer")
    theirs = Member.add_agent(owner: members(:viewer), name: "Theirs", role: "viewer")

    assert members(:editor).manages?(mine)
    assert_not members(:editor).manages?(theirs)
    assert_not members(:editor).oversees?(theirs)
    assert members(:owner).oversees?(theirs), "an owner sees and may deactivate every agent"
    assert_not members(:owner).manages?(theirs), "but only its own person changes its role and tokens"
    assert_equal [ mine ], members(:editor).visible_agents.to_a
    assert_equal [ mine, theirs ].sort_by(&:name), members(:owner).visible_agents.to_a
  end

  test "an agent is named with its owner's name wherever others see it" do
    agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "viewer")
    assert_equal "Sync bot (agent of Eddie Editor)", agent.label
    assert_equal "Eddie Editor", members(:editor).label
  end
end

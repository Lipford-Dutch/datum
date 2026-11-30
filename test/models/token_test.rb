require "test_helper"

# API tokens (M11): shown once, kept only as a digest, and refused when
# unknown, revoked, expired, or their agent cannot act.
class TokenTest < ActiveSupport::TestCase
  setup do
    @agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "editor")
  end

  test "a token is readable once, when made, and only its digest is stored" do
    token = Token.issue(@agent, name: "CI")
    text = token.token
    assert text.start_with?("datum_")
    assert_nil Token.find(token.id).token, "a token read back has no text"
    assert_equal Token.digest(text), token.token_digest
    stored = Token.connection.select_all("SELECT * FROM tokens").rows.flatten.map(&:to_s)
    assert_not stored.any? { it.include?(text) }, "the database holds no copy of the token"
    assert_equal token, Token.authenticate(text)
  end

  test "an unknown, revoked or expired token, or one of a deactivated agent or owner, does not authenticate" do
    assert_nil Token.authenticate("datum_nothing")
    assert_nil Token.authenticate("")
    assert_nil Token.authenticate(nil)

    revoked = Token.issue(@agent, name: "Revoked")
    revoked.revoke
    assert_nil Token.authenticate(revoked.token)

    expiring = Token.issue(@agent, name: "Soon", expires_in_days: "1")
    assert_equal expiring, Token.authenticate(expiring.token)
    travel 25.hours do
      assert_nil Token.authenticate(expiring.token)
    end

    live = Token.issue(@agent, name: "Live")
    Member.where(id: members(:editor).id).update_all(deactivated_at: Time.current)
    assert_nil Token.authenticate(live.token), "the agent's owner is deactivated"
    Member.where(id: members(:editor).id).update_all(deactivated_at: nil)
    @agent.deactivate
    assert_nil Token.authenticate(live.token), "the agent is deactivated"
  end

  test "a token needs a name, an expiry in range, and an agent" do
    assert_not Token.issue(@agent, name: " ").persisted?
    assert_equal [ "Expiry must be a whole number of days from 1 to 3650" ], Token.issue(@agent, name: "x", expires_in_days: "0").errors.full_messages
    assert_not Token.issue(members(:editor), name: "Mine").persisted?, "a person has no API tokens"
  end

  test "last used is recorded with the address, at most once a minute unless the address changes" do
    token = Token.issue(@agent, name: "CI")
    token.used_from("10.0.0.1")
    first = token.reload.last_used_at
    assert_equal "10.0.0.1", token.last_used_ip
    travel 10.seconds do
      token.used_from("10.0.0.1")
      assert_equal first, token.reload.last_used_at
      token.used_from("10.0.0.2")
      assert_equal "10.0.0.2", token.reload.last_used_ip
    end
  end
end

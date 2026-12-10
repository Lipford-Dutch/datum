# M11: the Agents screen.
module AgentsHelper
  # The roles a person may give an agent: theirs and those below.
  def agent_roles_for(person)
    Member::ROLES.select { person.role_allows?(it) }.map { [ it.capitalize, it ] }
  end

  def token_state(token)
    used = token.last_used_at ? "last used #{Clock.stamp(token.last_used_at)} from #{token.last_used_ip}" : "never used"
    return "Revoked #{Clock.stamp(token.revoked_at)} · #{used}" if token.revoked_at
    return "Expired #{Clock.day(token.expires_at)} · #{used}" unless token.usable?

    expiry = token.expires_at ? "expires #{Clock.day(token.expires_at)}" : "does not expire"
    "Made #{Clock.day(token.created_at)}, #{expiry} · #{used}"
  end
end

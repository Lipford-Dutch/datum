# M11: the Agents screen.
module AgentsHelper
  # The roles a person may give an agent: theirs and those below.
  def agent_roles_for(person)
    Member::ROLES.select { person.role_allows?(it) }.map { [ it.capitalize, it ] }
  end

  def token_state(token)
    used = token.last_used_at ? "last used #{token.last_used_at.utc.strftime("%Y-%m-%d %H:%M")} from #{token.last_used_ip}" : "never used"
    return "Revoked #{token.revoked_at.utc.strftime("%Y-%m-%d %H:%M")} · #{used}" if token.revoked_at
    return "Expired #{token.expires_at.utc.strftime("%Y-%m-%d")} · #{used}" unless token.usable?

    expiry = token.expires_at ? "expires #{token.expires_at.utc.strftime("%Y-%m-%d")}" : "does not expire"
    "Made #{token.created_at.utc.strftime("%Y-%m-%d")}, #{expiry} · #{used}"
  end
end

require "test_helper"
require Rails.root.join("db/migrate/20261130142813_deactivate_viewer_agents")

# #54: the migration that takes agents away from viewers: each viewer's
# agents are deactivated and their tokens revoked; nobody else's change.
class DeactivateViewerAgentsMigrationTest < ActiveSupport::TestCase
  test "a viewer's agents are deactivated and their tokens revoked; an editor's are left alone" do
    kept, kept_token = create_agent(members(:editor), role: "viewer", name: "Kept")
    gone, gone_token = create_agent(members(:owner), role: "viewer", name: "Gone")
    Member.where(id: members(:owner).id).update_all(role: "viewer") # a viewer with an agent, from before #54

    ActiveRecord::Migration.suppress_messages { DeactivateViewerAgents.new.up }

    assert gone.reload.deactivated_at
    assert Token.find_by(token_digest: Token.digest(gone_token)).revoked_at
    assert_nil kept.reload.deactivated_at
    assert_nil Token.find_by(token_digest: Token.digest(kept_token)).revoked_at
    assert Token.authenticate(kept_token)
  end
end

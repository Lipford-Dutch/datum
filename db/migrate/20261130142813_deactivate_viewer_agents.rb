# Viewers may not have agents (#54): agents whose person is a viewer are
# deactivated and their tokens revoked. Plain SQL, so it does not depend on
# the models as they are later. Not reversed: nothing says which agents to
# switch back on.
class DeactivateViewerAgents < ActiveRecord::Migration[8.1]
  def up
    agents = "SELECT agents.id FROM members agents JOIN members people ON people.id = agents.owner_id " \
             "WHERE agents.kind = 'agent' AND people.role = 'viewer'"
    execute "UPDATE tokens SET revoked_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP " \
            "WHERE revoked_at IS NULL AND member_id IN (#{agents})"
    execute "UPDATE members SET deactivated_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP " \
            "WHERE deactivated_at IS NULL AND id IN (#{agents})"
  end

  def down; end
end

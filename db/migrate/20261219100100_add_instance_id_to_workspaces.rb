require "securerandom"

class AddInstanceIdToWorkspaces < ActiveRecord::Migration[8.1]
  def up
    add_column :workspaces, :instance_id, :string
    execute("SELECT id FROM workspaces WHERE instance_id IS NULL").each do |row|
      id = row.is_a?(Hash) ? row["id"] : row.first
      execute("UPDATE workspaces SET instance_id = #{connection.quote(SecureRandom.uuid)} WHERE id = #{id.to_i}")
    end
    change_column_null :workspaces, :instance_id, false
  end

  def down
    remove_column :workspaces, :instance_id
  end
end

# A session's cookie carries a secret of its own (Session). The sessions from
# before have none to check, so they end: everyone signs in once more.
class AddSecretDigestToSessions < ActiveRecord::Migration[8.1]
  def up
    execute("DELETE FROM sessions")
    add_column :sessions, :secret_digest, :string, null: false
    add_index :sessions, :secret_digest, unique: true
  end

  def down
    remove_column :sessions, :secret_digest
  end
end

# M13: the whole workspace as a zip of files, made in the background and
# downloaded once through a one-time link.
class CreateWorkspaceExports < ActiveRecord::Migration[8.1]
  def change
    create_table :workspace_exports do |t|
      t.references :member, null: false, foreign_key: true
      t.string :state, null: false, default: "queued"
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :revoked_at
      t.string :message
      t.timestamps
    end
    add_index :workspace_exports, :token_digest, unique: true
  end
end

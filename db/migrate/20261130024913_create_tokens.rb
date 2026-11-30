# M11: an agent's API tokens. Only a SHA-256 digest of each is kept.
class CreateTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :tokens do |t|
      t.references :member, null: false, foreign_key: true
      t.string :name, null: false
      t.string :token_digest, null: false, index: { unique: true }
      t.datetime :last_used_at
      t.string :last_used_ip
      t.datetime :expires_at
      t.datetime :revoked_at
      t.timestamps
    end
  end
end

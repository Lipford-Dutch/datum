class CreateInvites < ActiveRecord::Migration[8.1]
  def change
    create_table :invites do |t|
      t.string :token_digest, null: false
      t.string :role, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.references :member, foreign_key: true
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :invites, :token_digest, unique: true
  end
end

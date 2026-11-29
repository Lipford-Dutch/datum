class CreatePasswordResets < ActiveRecord::Migration[8.1]
  def change
    create_table :password_resets do |t|
      t.string :token_digest, null: false
      t.references :member, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :password_resets, :token_digest, unique: true
  end
end

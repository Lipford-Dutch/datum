# M11: the first answer to an API POST sent with an Idempotency-Key, kept 24 hours.
class CreateIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :idempotency_keys do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status
      t.text :body
      t.datetime :created_at, null: false
    end
    add_index :idempotency_keys, %i[member_id key], unique: true
    add_index :idempotency_keys, :created_at
  end
end

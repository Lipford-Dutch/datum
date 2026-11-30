# M11: what an API POST sent with an Idempotency-Key did (its status and the
# ids of what it made), kept 24 hours, so a repeat answers it again read
# through Access as the agent is then, never a stored copy of the values.
class CreateIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :idempotency_keys do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status
      t.text :resource_ids # JSON: { "ids": [..], "many": true|false }
      t.datetime :created_at, null: false
    end
    add_index :idempotency_keys, %i[member_id key], unique: true
    add_index :idempotency_keys, :created_at
  end
end

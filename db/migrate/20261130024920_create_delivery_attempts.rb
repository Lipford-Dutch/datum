# M11: each try at sending a delivery, and what came of it.
class CreateDeliveryAttempts < ActiveRecord::Migration[8.1]
  def change
    create_table :delivery_attempts do |t|
      t.references :delivery, null: false, foreign_key: { on_delete: :cascade }
      t.integer :webhook_id # for the per-webhook rate limit; no foreign key, it goes with its delivery
      t.integer :status
      t.string :error
      t.integer :duration_ms
      t.datetime :created_at, null: false
    end
    add_index :delivery_attempts, %i[webhook_id created_at]
  end
end

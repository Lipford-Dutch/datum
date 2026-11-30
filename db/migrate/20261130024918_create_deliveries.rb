# M11: one event to send to a webhook (or, for M12's rules, to a one-off URL),
# queued in the write's transaction and sent after it commits.
class CreateDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :deliveries do |t|
      t.references :webhook, foreign_key: { on_delete: :cascade }, index: false
      t.string :url, null: false
      t.text :secret_ciphertext # only for a one-off URL; a webhook's own secret otherwise
      t.boolean :allow_private, null: false, default: false
      t.string :event, null: false
      t.text :payload, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.string :claim_token # the try that holds it while sending; a late finish of an abandoned try changes nothing
      t.datetime :next_attempt_at
      t.datetime :delivered_at
      t.integer :last_status
      t.string :last_error
      t.timestamps
    end
    add_index :deliveries, %i[webhook_id created_at]
    add_index :deliveries, %i[state next_attempt_at]
  end
end

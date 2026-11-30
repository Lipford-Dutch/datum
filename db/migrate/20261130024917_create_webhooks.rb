# M11: where row events are sent, set up by an owner.
class CreateWebhooks < ActiveRecord::Migration[8.1]
  def change
    create_table :webhooks do |t|
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :url, null: false
      t.text :secret_ciphertext, null: false
      t.text :table_ids # JSON list; null means every table
      t.text :events, null: false, default: "[]"
      t.boolean :allow_private, null: false, default: false
      t.datetime :failing_since
      t.datetime :drain_queued_at # a job draining its deliveries holds this lease
      t.datetime :disabled_at
      t.string :disabled_reason
      t.timestamps
    end
  end
end

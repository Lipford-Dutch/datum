# M12: a table's rules: one trigger and one action each, with their
# settings, who made it, whether it is on (and why not), its last run and
# its counters.
class CreateRules < ActiveRecord::Migration[8.1]
  def change
    create_table :rules do |t|
      t.references :table, null: false, foreign_key: { to_table: :pages, on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :name, null: false
      t.boolean :enabled, null: false, default: true
      t.string :disabled_reason # the sentence saying why it was switched off, when datum did it
      t.string :trigger, null: false
      t.text :trigger_settings, null: false, default: "{}"
      t.string :action, null: false
      t.text :action_settings, null: false, default: "{}"
      t.text :secret_ciphertext # "call a webhook": its signing secret, sealed like a webhook's
      t.integer :runs_per_hour, null: false, default: 10_000
      t.datetime :watch_from # "a date arrives": dates due before this never fire
      t.datetime :last_run_at
      t.string :last_error
      t.integer :runs_count, null: false, default: 0
      t.integer :failures_count, null: false, default: 0
      t.integer :failures_in_a_row, null: false, default: 0
      t.integer :skipped_count, null: false, default: 0
      t.datetime :window_started_at # the hour the rate limit counts in
      t.integer :window_count, null: false, default: 0
      t.datetime :drain_queued_at # the one job running its queued runs holds this
      t.timestamps
    end
  end
end

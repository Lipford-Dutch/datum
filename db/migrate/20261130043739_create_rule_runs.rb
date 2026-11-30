# M12: each time a rule was set off, and what came of it: queued, running,
# ran, skipped or failed with a sentence. depth is how many rules' writes
# led to it, so a chain of rules setting each other off stops.
class CreateRuleRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :rule_runs do |t|
      t.references :rule, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :row, foreign_key: { to_table: :pages, on_delete: :cascade }
      t.references :delivery, foreign_key: { on_delete: :nullify }, index: false
      t.integer :depth, null: false, default: 1
      t.boolean :manual, null: false, default: false # "Run now on a row"
      t.string :state, null: false, default: "queued"
      t.string :message
      t.string :claim_token
      t.timestamps
    end
    add_index :rule_runs, %i[rule_id state id]
    add_index :rule_runs, %i[rule_id id]
    add_index :rule_runs, %i[state updated_at]
  end
end

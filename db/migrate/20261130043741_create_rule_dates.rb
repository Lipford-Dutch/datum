# M12: the date values a "date arrives" rule has fired for, one line per
# rule, row and value, so it fires once per row per date, and again when
# the date changes to a new value.
class CreateRuleDates < ActiveRecord::Migration[8.1]
  def change
    create_table :rule_dates do |t|
      t.references :rule, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :row, null: false, foreign_key: { to_table: :pages, on_delete: :cascade }
      t.string :value, null: false
      t.datetime :created_at, null: false
    end
    add_index :rule_dates, %i[rule_id row_id value], unique: true
  end
end

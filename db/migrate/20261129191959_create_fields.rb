# A table's fields. key is the stable id a row's vals are keyed by ("f" and
# the field's id, set once the id is known, so a deleted field's key is never
# issued again: SQLite's AUTOINCREMENT never reuses an id). The primary
# field is the first: always text, its value the row's title.
class CreateFields < ActiveRecord::Migration[8.1]
  def change
    create_table :fields do |t|
      t.references :table, null: false, foreign_key: { to_table: :pages }, index: false
      t.string :key
      t.string :name, null: false
      t.string :type, null: false
      t.integer :position, null: false, default: 0
      t.boolean :primary, null: false, default: false
      t.text :options, null: false, default: "{}"
      t.timestamps
    end
    add_index :fields, %i[table_id key], unique: true
    add_index :fields, "table_id, lower(name)", unique: true, name: "index_fields_on_table_id_and_lower_name"
  end
end

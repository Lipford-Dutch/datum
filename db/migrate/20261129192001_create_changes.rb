# The change log: one row per field value (or field definition) that changed.
# Values are JSON text; nil means blank.
class CreateChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :changes do |t|
      t.references :page, null: false, foreign_key: true, index: false
      t.string :field_key, null: false
      t.text :old_value
      t.text :new_value
      t.references :member, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
    add_index :changes, %i[page_id created_at]
  end
end

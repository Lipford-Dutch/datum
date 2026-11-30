# The links between rows (M6): the source of truth for link fields. Each link
# is kept from both sides, one line per side: field (the link field on the
# from row's table), from row, to row, and its position in the from row's
# list. A row's vals mirror its lines for each link field.
class CreateLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :links do |t|
      t.references :field, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :from, null: false, foreign_key: { to_table: :pages, on_delete: :cascade }, index: false
      t.references :to, null: false, foreign_key: { to_table: :pages, on_delete: :cascade }
      t.integer :position, null: false, default: 0
      t.datetime :created_at, null: false
    end
    add_index :links, %i[field_id from_id to_id], unique: true
    add_index :links, %i[field_id from_id position]
  end
end

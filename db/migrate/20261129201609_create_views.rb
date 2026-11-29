# A table's saved views. layout is "grid" now; board, calendar and form come
# in M7 and M8. The settings are JSON text: filters and sorts in Rows::Query's
# shape, group_by one { field, direction } or null, and the field keys the
# view hides, orders and sizes. frozen_fields counts the visible fields, from
# the left, that stay put when the grid scrolls sideways.
class CreateViews < ActiveRecord::Migration[8.1]
  def change
    create_table :views do |t|
      t.references :table, null: false, foreign_key: { to_table: :pages }, index: false
      t.string :name, null: false
      t.string :layout, null: false, default: "grid"
      t.integer :position, null: false, default: 0
      t.text :filters, null: false, default: "[]"
      t.text :sorts, null: false, default: "[]"
      t.text :group_by
      t.text :hidden_fields, null: false, default: "[]"
      t.text :field_order, null: false, default: "[]"
      t.text :field_widths, null: false, default: "{}"
      t.integer :frozen_fields, null: false, default: 1
      t.timestamps
    end
    add_index :views, %i[table_id position]
  end
end

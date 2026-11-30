# M13: a file being imported into a new table, from its preview to its report.
class CreateImports < ActiveRecord::Migration[8.1]
  def change
    create_table :imports do |t|
      t.references :member, null: false, foreign_key: true
      t.integer :parent_id # where the table goes; null: the top level
      t.integer :table_id # the table made, once the member confirms; no foreign key: a cancelled import removes it
      t.integer :bulk_task_id
      t.string :filename, null: false
      t.string :format, null: false
      t.string :state, null: false, default: "preview"
      t.text :settings, null: false, default: "{}"
      t.text :preview, null: false, default: "{}"
      t.integer :total, null: false, default: 0
      t.integer :rows_done, null: false, default: 0
      t.integer :imported, null: false, default: 0
      t.text :report, null: false, default: "[]"
      t.integer :refused_count, null: false, default: 0
      t.string :message
      t.timestamps
    end
    add_index :imports, :table_id
  end
end

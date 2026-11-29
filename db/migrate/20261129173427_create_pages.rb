class CreatePages < ActiveRecord::Migration[8.1]
  def change
    create_table :pages do |t|
      t.references :parent, foreign_key: { to_table: :pages }, index: false
      t.string :kind, null: false, default: "page"
      t.string :title, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.text :vals
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.datetime :trashed_at
      t.timestamps
    end
    add_index :pages, %i[ parent_id position ]
    add_index :pages, :trashed_at
    add_index :pages, :updated_at
  end
end

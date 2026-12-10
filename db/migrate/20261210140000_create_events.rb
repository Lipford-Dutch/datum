class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.string :kind, null: false
      t.bigint :page_id, null: false
      t.bigint :table_id
      t.bigint :member_id
      t.text :payload, null: false, default: "{}"
      t.datetime :created_at, null: false
    end

    add_index :events, :created_at
    add_index :events, :table_id
    add_index :events, :kind
  end
end

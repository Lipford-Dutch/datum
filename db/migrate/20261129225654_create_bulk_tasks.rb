# Work too big for one request, done a chunk at a time in the background
# (BulkTask): what it was asked to do, captured when the member confirmed it
# (items, in order, and options), how far it has got (done of total), and
# what came of it (count, message). A clear of a large selection is one; an
# import (M13) will be another.
class CreateBulkTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :bulk_tasks do |t|
      t.references :table, null: false, foreign_key: { to_table: :pages }
      t.references :member, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :state, null: false, default: "queued"
      t.text :items, null: false, default: "[]"
      t.text :options, null: false, default: "{}"
      t.integer :total, null: false, default: 0
      t.integer :done, null: false, default: 0
      t.integer :count, null: false, default: 0
      t.string :message
      t.timestamps
    end
  end
end

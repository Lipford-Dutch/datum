# Comments on a page, a flat list. The body is Action Text (comment's
# "body"); a mention in it is an attachment naming the member. A deleted
# comment keeps its row (deleted_at) so the list still reads.
class CreateComments < ActiveRecord::Migration[8.1]
  def change
    create_table :comments do |t|
      t.references :page, null: false, foreign_key: true, index: false
      t.references :member, null: false, foreign_key: true
      t.datetime :edited_at
      t.datetime :deleted_at
      t.timestamps
    end
    add_index :comments, %i[page_id created_at]
  end
end

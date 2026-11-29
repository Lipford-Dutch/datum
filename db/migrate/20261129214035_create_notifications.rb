# In-app notifications: a member is told about a page (a mention, a comment,
# a person field set to them, or a rule's message). Removed with the page,
# comment or change they point at.
class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.references :page, null: false, foreign_key: { on_delete: :cascade }
      t.references :actor, foreign_key: { to_table: :members }
      t.references :comment, foreign_key: { on_delete: :cascade }
      t.references :change, foreign_key: { on_delete: :cascade }
      t.string :message
      t.datetime :read_at
      t.datetime :created_at, null: false
    end
    add_index :notifications, %i[member_id created_at]
    add_index :notifications, :created_at
  end
end

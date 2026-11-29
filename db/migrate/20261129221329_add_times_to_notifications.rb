# How many times the same thing was notified while unread: a flood of
# mentions on one page collapses into one notification ("12 times").
class AddTimesToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :times, :integer, default: 1, null: false
    add_index :notifications, %i[member_id page_id kind], where: "read_at IS NULL", name: "index_notifications_unread_on_member_page_kind"
  end
end

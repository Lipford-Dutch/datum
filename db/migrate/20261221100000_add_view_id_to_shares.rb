# #103: a public link can share one view of a table. A share with a view is
# that view's link; it goes when the view is deleted. A page keeps one live
# link of its own, and each view one live link, side by side.
class AddViewIdToShares < ActiveRecord::Migration[8.1]
  def change
    add_reference :shares, :view, foreign_key: { on_delete: :cascade }, index: true
    remove_index :shares, :page_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL", name: "index_shares_one_public_link"
    add_index :shares, :page_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NULL", name: "index_shares_one_public_link"
    add_index :shares, :view_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NOT NULL", name: "index_shares_one_view_link"
  end
end

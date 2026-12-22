# #103: a public link can share one view of a table. A share with a view is
# that view's link; it goes when the view is deleted. A page keeps one live
# link of its own, and each view one live link, side by side. When datum
# switches a view's link off itself (a field change dropped its filter),
# switched_off_reason says why, for the members who edit the view.
# view_guard holds what the link was made from (View#link_guard): what its
# rows are chosen and placed by, what the fields it shows are worked out
# from, and which fields those are. A view that no longer matches it
# reaches nothing; a field not on it is never shown.
class AddViewIdToShares < ActiveRecord::Migration[8.1]
  def up
    add_reference :shares, :view, foreign_key: { on_delete: :cascade }, index: true
    add_column :shares, :switched_off_reason, :text
    add_column :shares, :view_guard, :text
    remove_index :shares, name: "index_shares_one_public_link"
    add_index :shares, :page_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NULL", name: "index_shares_one_public_link"
    add_index :shares, :view_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NOT NULL", name: "index_shares_one_view_link"
  end

  # Without view_id a view's link would read as a link to its whole table,
  # so every view link is switched off first, while it can still be told
  # apart; only then do the old index and column come back.
  def down
    execute "UPDATE shares SET revoked_at = CURRENT_TIMESTAMP WHERE view_id IS NOT NULL AND revoked_at IS NULL"
    remove_index :shares, name: "index_shares_one_view_link"
    remove_index :shares, name: "index_shares_one_public_link"
    add_index :shares, :page_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL", name: "index_shares_one_public_link"
    remove_column :shares, :view_guard
    remove_column :shares, :switched_off_reason
    remove_reference :shares, :view, foreign_key: { on_delete: :cascade }, index: true
  end
end

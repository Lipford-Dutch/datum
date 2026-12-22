# #103: a public link can share one view of a table. A share with a view is
# that view's link; it goes when the view is deleted. A page keeps one live
# link of its own, and each view one live link, side by side. When datum
# switches a view's link off itself (a field change dropped its filter),
# switched_off_reason says why, for the members who edit the view.
# view_digest fingerprints what the view's link chooses and places its rows
# by (View#link_digest): when it no longer matches, the link reaches nothing.
# view_fields lists the fields the link shows (Computed::Sources#public_fields
# as its maker made or last saved it); it never shows a field not on it.
class AddViewIdToShares < ActiveRecord::Migration[8.1]
  def up
    add_reference :shares, :view, foreign_key: { on_delete: :cascade }, index: true
    add_column :shares, :switched_off_reason, :text
    add_column :shares, :view_digest, :string
    add_column :shares, :view_fields, :text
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
    remove_column :shares, :view_fields
    remove_column :shares, :view_digest
    remove_column :shares, :switched_off_reason
    remove_reference :shares, :view, foreign_key: { on_delete: :cascade }, index: true
  end
end

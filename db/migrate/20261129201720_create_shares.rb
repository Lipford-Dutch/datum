class CreateShares < ActiveRecord::Migration[8.1]
  def change
    # A grant on one page: to a member at a level, or by public link (only
    # the token's digest is kept). One share per member per page, and one
    # public link switched on per page.
    create_table :shares do |t|
      t.references :page, null: false, foreign_key: true, index: false
      t.references :member, foreign_key: true, index: false
      t.string :level
      t.string :token_digest
      t.datetime :revoked_at
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.timestamps
    end
    add_index :shares, %i[ page_id member_id ], unique: true
    add_index :shares, %i[ member_id page_id ]
    add_index :shares, :token_digest, unique: true
    add_index :shares, :page_id, unique: true, where: "member_id IS NULL AND revoked_at IS NULL", name: "index_shares_one_public_link"
  end
end

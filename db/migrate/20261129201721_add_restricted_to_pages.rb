class AddRestrictedToPages < ActiveRecord::Migration[8.1]
  def change
    # Open (every member by role) or restricted (only its shares, and owners).
    add_column :pages, :restricted, :boolean, default: false, null: false
    add_index :pages, :id, where: "restricted", name: "index_pages_restricted"
  end
end

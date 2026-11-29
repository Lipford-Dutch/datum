class AddBodyVersionToPages < ActiveRecord::Migration[8.1]
  def change
    # Counts body saves, so a save made from an older copy of the body is refused.
    add_column :pages, :body_version, :integer, null: false, default: 0
  end
end

class AddRowHeightToViews < ActiveRecord::Migration[8.1]
  def change
    add_column :views, :row_height, :string, default: "compact", null: false
  end
end

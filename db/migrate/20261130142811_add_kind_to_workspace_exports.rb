# What an owner downloads from the Export screen: the workspace as files
# ("files", M13) or a backup of the whole install ("backup", #54).
class AddKindToWorkspaceExports < ActiveRecord::Migration[8.1]
  def change
    add_column :workspace_exports, :kind, :string, null: false, default: "files"
  end
end

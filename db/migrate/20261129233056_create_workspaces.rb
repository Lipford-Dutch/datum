# M7: the workspace's own settings, one row. week_start is the day a
# calendar's weeks start on (0 Sunday to 6 Saturday).
class CreateWorkspaces < ActiveRecord::Migration[8.1]
  def change
    create_table :workspaces do |t|
      t.integer :week_start, null: false, default: 0
      t.timestamps
    end
  end
end

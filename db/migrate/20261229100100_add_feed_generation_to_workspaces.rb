# Changed by every restore, so an agent knows its place in the events feed is
# from other data (Api::Events, Datum::Restore).
class AddFeedGenerationToWorkspaces < ActiveRecord::Migration[8.1]
  def up
    add_column :workspaces, :feed_generation, :string
    execute("UPDATE workspaces SET feed_generation = lower(hex(randomblob(16)))")
    change_column_null :workspaces, :feed_generation, false
  end

  def down
    remove_column :workspaces, :feed_generation
  end
end

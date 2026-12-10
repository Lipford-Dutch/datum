# #72: a background task is worked on by one job at a time, the one holding
# its lease (BulkTask#run).
class AddLeaseToBulkTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :bulk_tasks, :lease_token, :string
    add_column :bulk_tasks, :leased_at, :datetime
  end
end

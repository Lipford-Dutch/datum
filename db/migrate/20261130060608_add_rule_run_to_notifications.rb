# M12: a rule's notification names its rule and the run that made it. The
# run is unique, so a run done again after a crash notifies once; the rule
# is what a flood collapses by, so two rules about one row stay two
# notifications. No foreign keys: runs are removed after 30 days and rules
# can be deleted, and a notification outlives both.
class AddRuleRunToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :rule_id, :integer
    add_column :notifications, :rule_run_id, :integer
    add_index :notifications, :rule_run_id, unique: true
  end
end

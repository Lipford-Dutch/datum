# M12: a change made by a rule names the rule, as a public form's names the
# form (M8). No foreign key: a rule can be deleted and the history stays,
# read as "Rule: a deleted rule".
class AddRuleToChanges < ActiveRecord::Migration[8.1]
  def change
    add_column :changes, :rule_id, :integer
    add_index :changes, :rule_id
    remove_check_constraint :changes, "member_id IS NOT NULL OR form_id IS NOT NULL", name: "changes_have_an_actor"
    add_check_constraint :changes, "member_id IS NOT NULL OR form_id IS NOT NULL OR rule_id IS NOT NULL", name: "changes_have_an_actor"
  end
end

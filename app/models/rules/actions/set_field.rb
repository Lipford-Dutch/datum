# "Set a field" (M12): a field of the same row to a fixed value, written
# through Rows::Write as the rule. The write is the rule's: the change log
# reads "Rule: <name>", and it can set off other rules, one deeper. It checks
# what any write checks (the value by its field type, a field datum sets),
# with the access of the member who made the rule, so a rule can do nothing
# on its table that member could not.
class Rules::Actions::SetField
  def initialize(rule, row, run)
    @rule = rule
    @row = row
    @run = run
  end

  # [state, sentence]; raises Rules::Runner::Failed.
  def call
    field = @rule.action_field or raise Rules::Runner::Failed, "The field this rule sets was deleted."
    value = @rule.action_settings["value"]
    result = Rows::Write.new(nil, rule: @rule, depth: @run.depth).update(@row, { field.key => value })
    raise Rules::Runner::Failed, result.problems.to_sentence unless result.ok?

    shown = field.value_type.format(value)
    return [ "ran", "#{field.name} was already #{shown.presence || "empty"}, so nothing changed." ] unless result.changed.key?(field.key)

    [ "ran", value.nil? ? "Cleared #{field.name}." : "Set #{field.name} to #{shown}." ]
  rescue Access::Denied
    raise Rules::Runner::Failed, "#{@rule.created_by.label}, who made this rule, may no longer change #{@rule.table.name}."
  end
end

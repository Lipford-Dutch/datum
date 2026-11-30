# "Notify a member" (M12): a chosen member, or the member in one of the
# row's person fields, through Notifier's rule notification (the bell and
# the list), with the rule's message and its {Field} values read for that
# member (Rules::Message). A member who may not view the row, or is
# deactivated, is not notified: the run is skipped and says so.
class Rules::Actions::Notify
  def initialize(rule, row, run)
    @rule = rule
    @row = row
    @run = run
  end

  # [state, sentence]
  def call
    member = recipient
    return [ "skipped", "Not run: #{who_is_missing} on this row." ] unless member
    return [ "skipped", "Not run: #{member.label} is deactivated." ] unless member.active?

    access = Access.new(member)
    return [ "skipped", "Not run: #{member.label} may not view this row." ] unless access.allow?(:view, @row)

    Notifier.new(nil).rule_message(member, page: @row, message: Rules::Message.new(@rule).render(@row, access), run: @run)
    [ "ran", "Notified #{member.label}." ]
  end

  private
    def settings = @rule.action_settings

    def recipient
      id = settings["member"] || (field = @rule.action_field) && @row.values[field.key]
      Member.find_by(id: id) if id
    end

    def who_is_missing
      field = @rule.action_field
      field ? "nobody is in #{field.name}" : "the person field this rule reads was deleted, so nobody is named"
    end
end

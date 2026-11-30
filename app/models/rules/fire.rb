# The rules a row write sets off (M12), worked out by Rows::Write inside the
# write's transaction once its values (recalculated ones too) are final,
# just beside M11's webhooks: only the rows written fire, never rows
# recalculated through a link. A rule that fires gets a run queued
# (Rules::Queue); its action runs in a job after the write commits.
#
# depth: how many rules' writes led to this write (0 for a member's), so the
# runs it queues are one deeper. by: the rule whose write this is, if any.
#
# A rule that cannot be worked out (its condition no longer fits its field)
# never stops the write: the rule records the failure instead.
class Rules::Fire
  def initialize(depth: 0, by: nil)
    @depth = depth
    @by = by
    @batch = nil
  end

  # For a batch of writes (a paste, Rows::Write#deferring_linked): each
  # table's rules are read once for all of them, not once a row.
  def batch
    @batch = {}
    yield
  ensure
    @batch = nil
  end

  # event: :created or :changed. before: { row id => values before the write }
  # (none for a new row: a new row's values are its change).
  def rows(event, table, rows, before: {})
    return if rows.empty? || !event.in?(%i[created changed])

    rules = rules_of(table)
    return if rules.empty?

    after = rows.to_h { [ it.id, it.values ] }
    rules.each do |rule|
      ids = fired(rule, event, after, before)
      Rules::Queue.new(rule).add(ids, depth: @depth + 1, by: @by) if ids.any?
    rescue Field::Type::Invalid, ActiveRecord::StatementInvalid => error
      rule.failed!("The condition could not be checked: #{error.message}")
    end
  end

  private
    # The table's rules that a write can set off: read for each write (a
    # chunk of added rows is one), or once for a batch, so a table with no
    # rules costs one small query a write or a batch.
    def rules_of(table)
      read = -> { Rule.uncached { Rule.switched_on.where(table_id: table.id).where.not(trigger: "date").order(:id).to_a } }
      @batch ? (@batch[table.id] ||= read.call) : read.call
    end

    def fired(rule, event, after, before)
      case rule.trigger
      when "created" then event == :created ? after.keys : []
      when "changed" then rule.condition.became_true(before, after)
      else []
      end
    end
end

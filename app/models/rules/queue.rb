# Queues a rule's runs (M12), in the caller's transaction (a write that set
# it off, or the date check), so a write rolled back runs nothing. After
# commit the rule's one drain job runs them (Rule#drain_later).
#
# Two limits, checked here, read uncached inside the caller's IMMEDIATE
# transaction so two writes at once both count:
#   - depth: a run set off by a chain of more than Rule::MAX_DEPTH rules'
#     writes is not run; it is recorded as failed on this rule, the one that
#     would have run next, with a sentence.
#   - the rate: at most the rule's runs_per_hour in an hour (counted from
#     the first run of the hour); the rest are recorded as skipped, counted
#     on the rule, and shown.
class Rules::Queue
  INSERT = 500 # runs inserted in one statement

  def initialize(rule)
    @rule = rule
  end

  # row_ids: the rows it fired for. by: the rule whose write set it off.
  def add(row_ids, depth:, by: nil)
    rule = Rule.uncached { Rule.find(@rule.id) }
    return too_deep(rule, row_ids, depth, by) if depth > Rule::MAX_DEPTH

    room = rate_room(rule)
    taken, skipped = row_ids.first(room), row_ids.drop(room)
    insert(rule, taken, depth: depth, state: "queued")
    if skipped.any?
      insert(rule, skipped, depth: depth, state: "skipped", message: "Skipped: this rule may run at most #{rule.runs_per_hour.to_fs(:delimited)} times an hour.")
      rule.skipped!(skipped.size)
    end
    Rule.where(id: rule.id).update_all([ "window_count = window_count + ?", taken.size ]) if taken.any?
    rule.drain_later if taken.any?
    taken.size
  end

  private
    # How many more runs fit in this hour; a new hour starts the count again.
    def rate_room(rule)
      if rule.window_started_at.nil? || rule.window_started_at <= 1.hour.ago
        Rule.where(id: rule.id).update_all(window_started_at: Time.current, window_count: 0)
        rule.window_count = 0
      end
      [ rule.runs_per_hour - rule.window_count, 0 ].max
    end

    def too_deep(rule, row_ids, depth, by)
      # Kept as written, so it names the other rule only by a name a member typed.
      message = "Stopped: #{by&.name.present? ? "the rule #{by.name}" : "another rule"} set this rule off in a chain of rules " \
        "setting each other off, #{depth} deep. Rules stop at #{Rule::MAX_DEPTH} so they cannot run forever."
      insert(rule, row_ids, depth: depth, state: "failed", message: message)
      rule.failed!(message)
      0
    end

    def insert(rule, ids, depth:, state:, message: nil)
      now = Time.current
      ids.each_slice(INSERT) do |slice|
        RuleRun.insert_all(slice.map { { rule_id: rule.id, row_id: it, depth: depth, state: state, message: message, created_at: now, updated_at: now } })
      end
    end
end

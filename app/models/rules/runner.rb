# Runs a rule's runs (M12): its action, for each run's row, each on its own,
# so one that fails never stops the rest (RunRulesJob gives it a batch it
# claimed; "Run now on a row" one run in the request). It records what came
# of each on the run (ran, skipped or failed with a sentence) and, once a
# batch, on the rule: its counters, its last error, and failing
# Rule::FAILURES_TO_STOP times in a row switches it off at once, saying why
# (the rest of the batch is then skipped).
#
# A rule acts with its maker's authority as it is now: before any action,
# once a batch, the member who made it (or last saved it) must still be
# active and allowed to edit the table; otherwise each run fails with the
# sentence, whatever the action.
#
# A run is skipped, not failed, when there is nothing to do: the rule was
# switched off since it was queued, its row went to the trash, or the
# member to notify may not view the row.
class Rules::Runner
  # An action that could not be done; the message is the sentence shown.
  class Failed < StandardError; end

  ACTIONS = { "set_field" => "Rules::Actions::SetField", "notify" => "Rules::Actions::Notify", "webhook" => "Rules::Actions::Webhook" }.freeze

  # The tally of a batch: counts, whether a run succeeded (which starts the
  # failures in a row again) and the failures since, and the last error.
  EMPTY = { ran: 0, skipped: 0, failed: 0, reset: false, since: 0, error: nil, error_changed: false }.freeze

  def initialize(rule)
    @rule = rule
    @tally = EMPTY.dup
  end

  # Runs each of runs (of this rule), then records the batch on the rule.
  # Answers each run's state.
  def call(runs)
    rows = Page.where(id: runs.map(&:row_id)).index_by(&:id)
    runs.map { run(it, rows[it.row_id]) }
  ensure
    record
  end

  # The sentence for a rule whose maker may no longer change its table.
  def self.maker_gone(rule)
    "#{Member.find_by(id: rule.created_by_id)&.label || "The member who made this rule"}, who made this rule, may no longer change #{rule.table.name}."
  end

  private
    # Asked once a batch, of the maker as they are now.
    def maker_allowed?
      return @maker_allowed unless @maker_allowed.nil?

      maker = Member.find_by(id: @rule.created_by_id)
      @maker_allowed = maker.present? && Access.new(maker).allow?(:edit, Page.find(@rule.table_id))
    end

    def run(run, row)
      return skip(run, "Not run: the rule was switched off.") unless @rule.enabled? || run.manual?
      return skip(run, "Not run: the row is in the trash.") unless row&.row? && row.parent_id == @rule.table_id && !row.in_trash?
      raise Failed, self.class.maker_gone(@rule) unless maker_allowed?

      state, message = ACTIONS.fetch(@rule.action).constantize.new(@rule, row, run).call
      return skip(run, message) if state == "skipped"

      run.finish("ran", message)
      @tally[:ran] += 1
      # A webhook's run succeeds when its delivery arrives (RuleRun.delivery_finished), not when it is queued.
      @tally.merge!(reset: true, since: 0, error: nil, error_changed: true) unless @rule.action == "webhook"
      "ran"
    rescue Failed => failure
      failed(run, failure.message)
    rescue StandardError => error
      Rails.logger.error("Rule #{run.rule_id} run #{run.id} raised #{error.class}: #{error.message}")
      failed(run, "datum could not run this rule (#{error.class.name.demodulize}).")
    end

    def skip(run, message)
      run.finish("skipped", message)
      @tally[:skipped] += 1
      "skipped"
    end

    def failed(run, message)
      run.finish("failed", message)
      @tally[:failed] += 1
      @tally[:since] += 1
      @tally.merge!(error: message.to_s.truncate(250), error_changed: true)
      record if @rule.enabled? && (@tally[:reset] ? 0 : @rule.failures_in_a_row) + @tally[:since] >= Rule::FAILURES_TO_STOP
      "failed"
    end

    # The batch so far onto the rule, in one statement (leaving updated_at,
    # the version of its settings, alone); past the limit of failures in a
    # row, the rule is switched off.
    # Relative to the rule as it is in the database, so a count another job
    # added meanwhile (a webhook's delivery given up) is kept.
    def record
      tally = @tally
      return if tally.values_at(:ran, :skipped, :failed).sum.zero?

      Rule.where(id: @rule.id).update_all([ "runs_count = runs_count + ?, skipped_count = skipped_count + ?, failures_count = failures_count + ?, " \
        "failures_in_a_row = CASE WHEN ? THEN ? ELSE failures_in_a_row + ? END, " \
        "last_error = CASE WHEN ? THEN ? ELSE last_error END, last_run_at = ?",
        tally[:ran], tally[:skipped], tally[:failed], tally[:reset], tally[:since], tally[:since],
        tally[:error_changed], tally[:error], Time.current ])
      @tally = EMPTY.dup
      @rule.reload
      return unless @rule.enabled? && @rule.failures_in_a_row >= Rule::FAILURES_TO_STOP

      @rule.switch_off!("Switched off: it failed #{Rule::FAILURES_TO_STOP} times in a row. The last: #{@rule.last_error}")
    end
end

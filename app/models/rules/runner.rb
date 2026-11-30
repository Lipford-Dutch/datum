# Runs a rule's runs (M12): its action, for each run's row, each on its own,
# so one that fails never stops the rest (RunRulesJob gives it a batch it
# claimed; "Run now on a row" one run in the request). It records what came
# of each on the run (ran, skipped or failed with a sentence) and, once a
# batch, on the rule: its counters, its last error, and failing
# Rule::FAILURES_TO_STOP times in a row switches it off at once, saying why
# (the rest of the batch is then skipped).
#
# A run is skipped, not failed, when there is nothing to do: the rule was
# switched off since it was queued, its row went to the trash, or the
# member to notify may not view the row.
class Rules::Runner
  # An action that could not be done; the message is the sentence shown.
  class Failed < StandardError; end

  ACTIONS = { "set_field" => "Rules::Actions::SetField", "notify" => "Rules::Actions::Notify", "webhook" => "Rules::Actions::Webhook" }.freeze

  def initialize(rule)
    @rule = rule
    @tally = { ran: 0, skipped: 0, failed: 0, in_a_row: rule.failures_in_a_row, last_error: rule.last_error }
  end

  # Runs each of runs (of this rule), then records the batch on the rule.
  # Answers each run's state.
  def call(runs)
    rows = Page.where(id: runs.map(&:row_id)).index_by(&:id)
    runs.map { run(it, rows[it.row_id]) }
  ensure
    record
  end

  private
    def run(run, row)
      return skip(run, "Not run: the rule was switched off.") unless @rule.enabled? || run.manual?
      return skip(run, "Not run: the row is in the trash.") unless row&.row? && row.parent_id == @rule.table_id && !row.in_trash?

      state, message = ACTIONS.fetch(@rule.action).constantize.new(@rule, row, run).call
      return skip(run, message) if state == "skipped"

      run.finish("ran", message)
      @tally[:ran] += 1
      @tally[:in_a_row] = 0
      @tally[:last_error] = nil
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
      @tally[:in_a_row] += 1
      @tally[:last_error] = message.to_s.truncate(250)
      record if @tally[:in_a_row] >= Rule::FAILURES_TO_STOP && @rule.enabled?
      "failed"
    end

    # The batch so far onto the rule, in one statement (leaving updated_at,
    # the version of its settings, alone); past the limit of failures in a
    # row, the rule is switched off.
    def record
      tally = @tally
      return if tally.values_at(:ran, :skipped, :failed).sum.zero?

      Rule.where(id: @rule.id).update_all([ "runs_count = runs_count + ?, skipped_count = skipped_count + ?, failures_count = failures_count + ?, " \
        "failures_in_a_row = ?, last_error = ?, last_run_at = ?",
        tally[:ran], tally[:skipped], tally[:failed], tally[:in_a_row], tally[:last_error], Time.current ])
      @tally = tally.merge(ran: 0, skipped: 0, failed: 0)
      return unless @rule.enabled? && tally[:in_a_row] >= Rule::FAILURES_TO_STOP

      @rule.switch_off!("Switched off: it failed #{Rule::FAILURES_TO_STOP} times in a row. The last: #{tally[:last_error]}")
    end
end

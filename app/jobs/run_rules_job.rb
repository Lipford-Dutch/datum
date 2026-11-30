# Runs rules' queued runs (M12), in two ways:
#   rule_id: the one job that drains a rule's runs, oldest first, BATCH at a
#     time, each on its own (Rules::Runner), so one that fails never stops
#     the rest. It holds the rule's drain lease while it works (Rule#drain_later
#     queued it holding it: leased), gives its thread back after SLICE and
#     comes back, and once nothing is queued lets the lease go. A paste of
#     5,000 rows queues 5,000 runs and one job.
#   nothing: the minute's sweep. It takes back runs left "running" by a
#     process that ended, starts the drain of every rule with queued runs,
#     and removes finished runs older than RuleRun::KEEP_FOR.
class RunRulesJob < ApplicationJob
  queue_as :default

  BATCH = 100 # runs claimed at a time
  SLICE = 30.seconds
  SWEEP = 1_000

  def perform(rule_id = nil, leased: false)
    rule_id ? drain(Rule.find_by(id: rule_id), leased: leased) : sweep
  end

  private
    def drain(rule, leased:)
      return unless rule
      return unless leased || rule.take_lease

      started = Time.current
      loop do
        return come_back(rule) if Time.current - started > SLICE

        runs = RuleRun.claim(rule, BATCH)
        break if runs.empty?

        rule.reload # its settings and whether it is on, as they are now, once a batch
        ActiveSupport::Notifications.instrument("batch.rules", rule_id: rule.id, runs: runs.size) { Rules::Runner.new(rule).call(runs) }
        rule.keep_lease
      end
      rule.release_lease
      # A run queued just as the lease went: drain it now, unless another job took it.
      drain(rule, leased: true) if rule.queued_runs? && rule.take_lease
    end

    # Again later, keeping the lease so no other drain starts meanwhile.
    def come_back(rule)
      rule.keep_lease
      self.class.perform_later(rule.id, leased: true)
    end

    def sweep
      RuleRun.where(state: "running").where(updated_at: ...RuleRun::STUCK_AFTER.ago)
        .update_all(state: "queued", claim_token: nil, updated_at: Time.current)
      Rule.where(id: RuleRun.where(state: "queued").select(:rule_id)).find_each(&:drain_later)
      old = RuleRun.finished.where(updated_at: ...RuleRun::KEEP_FOR.ago).limit(SWEEP).ids
      RuleRun.where(id: old).delete_all if old.any?
    end
end

# Rules to test with (M12), made through Rules::Edit as the rule screen
# makes them, and a way to run what they queued.
module RuleTestHelper
  # Makes a rule on table from settings (string keys, as the form sends
  # them), failing on a refusal.
  def create_rule(table, given = {}, member: members(:owner), **settings)
    result = Rules::Edit.new(member, table).create(given.merge(settings).stringify_keys)
    assert result.ok?, result.problems.to_sentence
    result.rule
  end

  # Runs every queued rule run, and what those runs set off, now.
  def run_rules
    perform_enqueued_jobs(only: RunRulesJob) while enqueued_jobs.any? { it["job_class"] == "RunRulesJob" }
  end

  def runs_of(rule) = RuleRun.where(rule_id: rule.id).order(:id)
end

ActiveSupport.on_load(:active_support_test_case) { include RuleTestHelper }

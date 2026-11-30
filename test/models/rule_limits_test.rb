require "test_helper"

# A rule cannot run away (M12): chains stop at a depth, a rule that keeps
# failing switches off, runs are rate limited per rule, and many rows queue
# their runs in batches without running them in the write.
class RuleLimitsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @write = Rows::Write.new(members(:owner))
  end

  test "two rules that set each other off stop at depth 5, with the error on the rule that would have run next" do
    count = add_field(@table, "Count", "number")
    one_to_two = create_rule(@table, name: "One to two", trigger: "changed", watch_field: count.key, op: "=", value: "1",
      action: "set_field", set_field: count.key, set_value: "2")
    two_to_one = create_rule(@table, name: "Two to one", trigger: "changed", watch_field: count.key, op: "=", value: "2",
      action: "set_field", set_field: count.key, set_value: "1")

    @write.update(Page.find(@jobs.roof.id), { count.key => "1" })
    run_rules

    runs = RuleRun.where(row_id: @jobs.roof.id).order(:id)
    assert_equal [ 1, 2, 3, 4, 5, 6 ], runs.map(&:depth)
    assert_equal [ one_to_two, two_to_one, one_to_two, two_to_one, one_to_two, two_to_one ].map(&:id), runs.map(&:rule_id)
    assert_equal %w[ran ran ran ran ran failed], runs.map(&:state)
    assert_equal "Stopped: the rule One to two set this rule off in a chain of rules setting each other off, 6 deep. " \
      "Rules stop at 5 so they cannot run forever.", two_to_one.reload.last_error
    assert_equal 2, Page.find(@jobs.roof.id).values[count.key], "the last write stands"
    assert_nil one_to_two.reload.last_error
  end

  test "a rule that fails 20 times in a row is switched off and says why" do
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: @jobs.status.key, set_value: "Done")
    # Its value no longer fits once the choice is gone; a rule left on (as if it had not been switched off) fails each run.
    Fields::Shape.new(members(:owner), @table).update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "Open" } ])
    rule.reload.update!(enabled: true, disabled_reason: nil)
    @write.create_rows(@table, Array.new(19) { { @jobs.name.key => "Job #{it}" } })
    run_rules
    assert rule.reload.enabled?, "19 failures: still on"
    assert_equal 19, rule.failures_in_a_row

    @write.create(@table, @jobs.name.key => "Job 20")
    run_rules
    rule.reload
    assert_not rule.enabled?
    assert_equal "Switched off: it failed 20 times in a row. The last: That choice of Status was deleted. Choose another.", rule.disabled_reason
    assert_equal 20, rule.failures_count
  end

  test "a success between failures starts the count again" do
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "10")
    rule.update!(failures_in_a_row: 19)
    @write.create(@table, @jobs.name.key => "Shed")
    run_rules
    assert_equal [ 0, true ], [ rule.reload.failures_in_a_row, rule.enabled? ]
  end

  test "runs are limited per rule per hour; what is skipped is counted" do
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "10", runs_per_hour: "2")
    @write.create_rows(@table, Array.new(3) { { @jobs.name.key => "Job #{it}" } })
    run_rules
    assert_equal %w[ran ran skipped], runs_of(rule).pluck(:state)
    assert_equal "Skipped: this rule may run at most 2 times an hour.", runs_of(rule).last.message
    assert_equal 1, rule.reload.skipped_count

    travel 61.minutes do
      @write.create(@table, @jobs.name.key => "Later")
      run_rules
      assert_equal "ran", runs_of(rule).last.state, "a new hour"
    end
  end

  test "5,000 rows added with a rule on create: the write only queues, one job drains every run in batches" do
    lead = add_field(@table, "Lead", "person")
    rule = create_rule(@table, trigger: "created", action: "notify", notify: "member:#{members(:editor).id}", message: "{Name}")
    batches = []
    counting = ->(*, payload) { batches << payload[:runs] }
    started = Time.current
    assert_enqueued_jobs 1, only: RunRulesJob do
      @write.create_rows(@table, Array.new(5_000) { { @jobs.name.key => "Job #{it}", lead.key => nil } })
    end
    assert_operator Time.current - started, :<, 20, "adding the rows does not run the rules"
    assert_equal 5_000, runs_of(rule).where(state: "queued").count
    assert_equal 0, Notification.where(kind: "rule").count

    ActiveSupport::Notifications.subscribed(counting, "batch.rules") { run_rules }
    assert_equal 5_000, runs_of(rule).where(state: "ran").count, "every row got its run"
    assert_equal [ RunRulesJob::BATCH ] * (5_000 / RunRulesJob::BATCH), batches
    assert_equal 5_000, Notification.where(member: members(:editor), kind: "rule").count
  end

  test "a 10,000-row import with a rule on create: one job, a run for every row, and the import stays fast" do
    import = upload_import("Name,Qty\n" + (1..10_000).map { "Row #{it},#{it}\n" }.join)
    import.start!
    table = import.reload.table
    rule = create_rule(table, trigger: "created", action: "set_field", set_field: table.fields.reload.find { it.name == "Qty" }.key, set_value: "0")
    started = Time.current
    assert_enqueued_jobs 1, only: RunRulesJob do
      perform_enqueued_jobs(only: BulkTaskJob)
    end
    assert_operator Time.current - started, :<, 60, "the import only queues the runs"
    assert_equal [ "done", 10_000 ], [ import.reload.state, import.imported ]
    assert_equal 10_000, runs_of(rule).where(state: "queued").count, "every imported row has its run"
    assert_equal table.live_rows.pluck(:id).sort, runs_of(rule).pluck(:row_id).sort
  end

  test "a value a rule sets is searchable: its write goes through the write path, which indexes it" do
    note = add_field(@table, "Note", "text")
    create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done", action: "set_field",
      set_field: note.key, set_value: "quokka inspection booked")
    @write.update(Page.find(@jobs.roof.id), { @jobs.status.key => "Done" })
    assert_empty Search.new(members(:owner)).find("quokka").rows.items
    run_rules
    assert_equal [ "Roof" ], Search.new(members(:owner)).find("quokka").rows.items.map { it.page.title }
  end
end

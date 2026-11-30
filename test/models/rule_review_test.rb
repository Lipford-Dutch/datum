require "test_helper"

# What the first review of M12 found, each held here: names never derived
# from values, private addresses an owner's act for one URL, the maker's
# authority checked before any action, a rule's notifications its own, every
# member a rule names, a table with no rules costing one query a batch,
# a webhook's outcome counted, and a date rule ignoring a table in the trash.
class RuleReviewTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @write = Rows::Write.new(members(:owner))
  end

  def done(row) = @write.update(Page.find(row.id), { @jobs.status.key => "Done" })

  test "a rule saved without a name stores none and is called by its sentence, built for each reader" do
    rule = create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "set_field", set_field: @jobs.price.key, set_value: "5")
    assert_equal "", rule.name
    assert_equal "When Status becomes Done, set Price to $5.00", rule.label(access: Access.new(members(:editor)))
    named = create_rule(@table, name: "Price it", trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "5")
    assert_equal "Price it", named.label(access: Access.new(members(:editor)))
  end

  test "an editor cannot move an owner's private-address webhook rule to another private address, nor allow one" do
    listener = WebhookListener.new
    rule = create_rule(@table, trigger: "created", action: "webhook", url: listener.url, allow_private: "1")
    edit = Rules::Edit.new(members(:editor), @table)
    base = { "trigger" => "created", "action" => "webhook" }

    moved = edit.update(rule, base.merge("url" => "http://10.1.2.3:6379/"))
    assert_equal [ "10.1.2.3 is at 10.1.2.3, a private address on this machine's network. An owner can allow private addresses for this rule." ], moved.problems
    asked = edit.update(rule, base.merge("url" => "http://10.1.2.3:6379/", "allow_private" => "1"))
    assert_equal [ "Only an owner can let a rule reach a private address." ], asked.problems
    assert_equal listener.url, rule.reload.action_settings["url"]

    renamed = edit.update(rule, base.merge("url" => listener.url, "name" => "Ping the listener"))
    assert renamed.ok?, renamed.problems.to_sentence
    assert_equal [ true, members(:editor).id ], [ rule.reload.action_settings["allow_private"], rule.created_by_id ], "the owner's allowance stays with its URL"
  ensure
    listener&.close
  end

  test "a notify rule fails once its maker may no longer change the table, like every action" do
    rule = create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "notify", notify: "member:#{members(:owner).id}", message: "{Name}", member: members(:editor))
    members(:editor).change_role("viewer")
    done(@jobs.roof)
    run_rules

    run = runs_of(rule).sole
    assert_equal [ "failed", "Eddie Editor, who made this rule, may no longer change Jobs." ], [ run.state, run.message ]
    assert_equal 0, Notification.where(kind: "rule").count
  end

  test "two rules notifying one member about one row make two notifications; one rule's flood collapses" do
    2.times { |i| create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "notify", notify: "member:#{members(:editor).id}", message: "Rule #{i + 1}: {Name}") }
    done(@jobs.roof)
    run_rules
    assert_equal [ "Rule 1: Roof", "Rule 2: Roof" ], Notification.where(member: members(:editor), kind: "rule").order(:id).pluck(:message)

    @write.update(Page.find(@jobs.roof.id), { @jobs.status.key => "Open" })
    done(@jobs.roof)
    run_rules
    assert_equal [ [ "Rule 1: Roof", 2 ], [ "Rule 2: Roof", 2 ] ], Notification.where(member: members(:editor), kind: "rule").order(:message).pluck(:message, :times)
  end

  test "a run done twice (after a crash) notifies once and sends one delivery" do
    notify = create_rule(@table, trigger: "created", action: "notify", notify: "member:#{members(:editor).id}", message: "{Name}")
    hook = resolving("hooks.example.test" => [ "93.184.216.34" ]) do
      create_rule(@table, trigger: "created", action: "webhook", url: "http://hooks.example.test/x")
    end
    [ notify, hook ].each do |rule|
      run = RuleRun.create!(rule: rule, row: @jobs.roof, state: "running")
      resolving("hooks.example.test" => [ "93.184.216.34" ]) { 2.times { Rules::Runner.new(rule).call([ RuleRun.find(run.id) ]) } }
    end
    assert_equal 1, Notification.where(kind: "rule").count
    assert_equal 1, Delivery.where(url: "http://hooks.example.test/x").count
  end

  test "deactivating a member a rule sets a person field to switches it off with a sentence" do
    lead = add_field(@table, "Lead", "person")
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: lead.key, set_value: members(:editor).name)
    assert members(:editor).deactivate
    assert_equal "Switched off: Eddie Editor, whom it names, was deactivated. Choose another member and it switches on again.", rule.reload.disabled_reason
    assert_includes Rules::Edit.new(members(:owner), @table).switch_on(rule).problems, "Eddie Editor, whom it names, is deactivated. Choose another member."
  end

  test "a table with no rules costs one query on rules for a whole paste" do
    ids = @table.live_rows.pluck(:id)
    rows = (ids * 250).map { { "id" => it, "values" => { @jobs.price.key => rand(1000).to_s } } }
    asked = 0
    counting = ->(*, payload) { asked += 1 if payload[:sql].include?('FROM "rules"') }
    ActiveSupport::Notifications.subscribed(counting, "sql.active_record") { Rows::Batch.new(members(:owner), @table).call(rows: rows) }
    assert_equal 1, asked
  end

  test "a writer that writes again later sees a rule added in between" do
    @write.update(Page.find(@jobs.roof.id), { @jobs.price.key => "1" })
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "2")
    @write.create(@table, @jobs.name.key => "Shed")
    assert_equal 1, runs_of(rule).count
  end

  test "a webhook rule's run fails, and counts, when its delivery is given up; a delivered one clears the count" do
    listener = WebhookListener.new
    listener.status = 500
    rule = create_rule(@table, trigger: "created", action: "webhook", url: listener.url, allow_private: "1")
    rule.reload.update_columns(failures_in_a_row: 19)
    perform_enqueued_jobs(only: DeliverWebhooksJob) { @write.create(@table, @jobs.name.key => "Shed") ; run_rules }
    run = runs_of(rule).sole
    assert_equal [ "ran", 19 ], [ run.state, rule.reload.failures_in_a_row ], "queued is not yet a success"

    travel 2.days do
      perform_enqueued_jobs(only: DeliverWebhooksJob) { DeliverWebhooksJob.perform_now([ run.reload.delivery_id ]) }
    end
    run.reload
    assert_equal "failed", run.state
    assert_match(/\AThe webhook never took the delivery: .+ Tried \d+ times over a day\.\z/, run.message)
    rule.reload
    assert_not rule.enabled?, "the 20th failure in a row switches it off"
    assert_match(/\ASwitched off: it failed 20 times in a row\./, rule.disabled_reason)

    listener.status = 200
    Rules::Edit.new(members(:owner), @table).update(rule, { "trigger" => "created", "action" => "webhook", "url" => listener.url, "allow_private" => "1" })
    perform_enqueued_jobs(only: DeliverWebhooksJob) { @write.create(@table, @jobs.name.key => "Barn") ; run_rules }
    assert_equal [ 0, nil ], [ rule.reload.failures_in_a_row, rule.last_error ]
  ensure
    listener&.close
  end

  test "a date that passes while the table is in the trash is not fired when the table is restored" do
    due = add_field(@table, "Due", "date")
    travel_to Time.utc(2026, 12, 1, 9) do
      rule = create_rule(@table, trigger: "date", date_field: due.key, action: "set_field", set_field: @jobs.price.key, set_value: "1")
      @write.update(Page.find(@jobs.roof.id), { due.key => "2026-12-02" })
      Page.find(@table.id).trash(by: members(:owner))
      travel 1.day
      RuleDatesJob.perform_now # the 2nd: Due arrives while Jobs is in the trash
      travel 1.day
      RuleDatesJob.perform_now
      Page.find(@table.id).restore
      travel 1.hour
      RuleDatesJob.perform_now
      run_rules
      assert_empty runs_of(rule)
    end
  end
end

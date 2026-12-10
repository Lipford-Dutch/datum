require "test_helper"

# Rules (M12): each trigger fires exactly when it should, each action does
# what it says and is logged as the rule, and a rule's write can do nothing
# an editor of the table could not.
class RulesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @paid = add_field(@table, "Paid", "checkbox")
    @write = Rows::Write.new(members(:owner))
  end

  def status(row, choice) = @write.update(Page.find(row.id), { @jobs.status.key => choice })

  def paid?(row) = Page.find(row.id).values[@paid.key] == true

  def paid_when_done
    create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "set_field", set_field: @paid.key, set_value: "true")
  end

  test "a row is created: the rule fires for each new row, and only for new rows" do
    rule = create_rule(@table, trigger: "created", action: "set_field", set_field: @paid.key, set_value: "true")
    shed = @write.create(@table, @jobs.name.key => "Shed").row
    status(@jobs.roof, "Done")
    run_rules

    assert paid?(shed)
    assert_not paid?(@jobs.roof), "a change is not a create"
    assert_equal [ [ shed.id, "ran" ] ], runs_of(rule).pluck(:row_id, :state)
  end

  test "a field changes to a value: it fires on the write that makes it true, not on later writes that keep it true" do
    rule = paid_when_done
    status(@jobs.roof, "Done")
    run_rules
    assert paid?(@jobs.roof)

    @write.update(Page.find(@jobs.roof.id), { @jobs.price.key => "1300" })
    status(@jobs.roof, "Done")
    run_rules
    assert_equal 1, runs_of(rule).count, "still Done: no second run"

    @write.update(Page.find(@jobs.roof.id), { @paid.key => false })
    status(@jobs.roof, "Open")
    status(@jobs.roof, "Done")
    run_rules
    assert_equal 2, runs_of(rule).count, "Done again after Open: a second run"
    assert paid?(@jobs.roof)

    created = @write.create(@table, @jobs.name.key => "Barn", @jobs.status.key => "Done").row
    @write.create(@table, @jobs.name.key => "Gate", @jobs.status.key => "Open")
    run_rules
    assert paid?(created), "a row added already Done became Done"
    assert_equal 3, runs_of(rule).count
  end

  test "comparisons and emptiness: Price > 1000, Due is not empty" do
    due = add_field(@table, "Due", "date")
    big = create_rule(@table, trigger: "changed", watch_field: @jobs.price.key, op: ">", value: "1000",
      action: "set_field", set_field: @paid.key, set_value: "true")
    dated = create_rule(@table, trigger: "changed", watch_field: due.key, op: "is_not_empty",
      action: "set_field", set_field: @jobs.status.key, set_value: "Done")
    @write.update(Page.find(@jobs.fence.id), { @jobs.price.key => "999" })
    @write.update(Page.find(@jobs.fence.id), { @jobs.price.key => "1001" })
    @write.update(Page.find(@jobs.fence.id), { @jobs.price.key => "2000" })
    @write.update(Page.find(@jobs.roof.id), { due.key => "2026-12-01" })
    @write.update(Page.find(@jobs.roof.id), { due.key => "2026-12-02" })
    run_rules

    assert_equal [ @jobs.fence.id ], runs_of(big).pluck(:row_id), "only the write that went past 1000"
    assert_equal [ @jobs.roof.id ], runs_of(dated).pluck(:row_id), "only the write that filled it in"
    assert_equal @jobs.done, Page.find(@jobs.roof.id).values[@jobs.status.key]
    assert_equal "When Price becomes more than $1,000.00, set Paid to Yes", big.sentence
    assert_equal "When Due is filled in, set Status to Done", dated.sentence
  end

  test "set a field is logged as the rule, not as a member, and its webhook payload says so" do
    rule = paid_when_done
    status(@jobs.roof, "Done")
    run_rules

    change = Change.where(page_id: @jobs.roof.id, field_key: @paid.key).sole
    assert_nil change.member_id
    assert_equal rule.id, change.rule_id
    assert_equal "Rule: #{rule.label} ticked Paid", Activity::Sentences.new(Page.find(@jobs.roof.id), [ change ]).for(change)
    rule.destroy!
    assert_equal "Rule: a deleted rule ticked Paid", Activity::Sentences.new(Page.find(@jobs.roof.id), [ change.reload ]).for(change)
  end

  test "notify a member: the message carries the row's values, and a member who may not view the row is not notified" do
    rule = create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "notify", notify: "member:#{members(:editor).id}", message: "{Name} is done at {Price}")
    status(@jobs.roof, "Done")
    run_rules

    note = Notification.where(member: members(:editor), kind: "rule").sole
    assert_equal "Roof is done at $1,200.00", note.message
    assert_nil note.actor, "no member acted"
    assert_equal "When Status becomes Done, notify Eddie Editor", rule.sentence

    Sharing.new(members(:owner), Page.find(@table.id)).restrict
    status(@jobs.fence, "Open")
    status(@jobs.fence, "Done")
    run_rules
    assert_equal 1, Notification.where(member: members(:editor)).count
    assert_equal [ "ran", "skipped" ], runs_of(rule).pluck(:state)
    assert_equal "Not run: Eddie Editor may not view this row.", runs_of(rule).last.message
  end

  test "notify the member in a person field" do
    lead = add_field(@table, "Lead", "person")
    create_rule(@table, trigger: "created", action: "notify", notify: "field:#{lead.key}", message: "New job: {Name}")
    @write.create(@table, @jobs.name.key => "Shed", lead.key => members(:editor).id)
    @write.create(@table, @jobs.name.key => "Barn")
    run_rules

    assert_equal [ "New job: Shed" ], Notification.where(member: members(:editor), kind: "rule").pluck(:message)
  end

  test "a rule's write cannot do what an editor of the table could not" do
    refusal = ->(settings) { Rules::Edit.new(members(:editor), @table).create(settings).problems }
    base = { "trigger" => "created", "action" => "set_field" }
    created = add_field(@table, "Added", "created_time")
    assert_equal [ "A rule cannot set Added: datum sets it, or it holds links or files." ], refusal.call(base.merge("set_field" => created.key, "set_value" => "x"))
    assert_match(/\APrice is not a number/, refusal.call(base.merge("set_field" => @jobs.price.key, "set_value" => "lots")).sole)
    assert_equal [ "Status has no choice called Maybe." ], refusal.call(base.merge("set_field" => @jobs.status.key, "set_value" => "Maybe"))

    rule = create_rule(@table, base.merge(set_field: @paid.key, set_value: "true"), member: members(:editor))
    Sharing.new(members(:owner), Page.find(@table.id)).restrict # the editor who made it may no longer change Jobs
    @write.create(@table, @jobs.name.key => "Shed")
    run_rules
    run = runs_of(rule).sole
    assert_equal [ "failed", "Eddie Editor, who made this rule, may no longer change Jobs." ], [ run.state, run.message ]
    assert_not paid?(Page.rows.find_by(title: "Shed"))
    assert_equal "Eddie Editor, who made this rule, may no longer change Jobs.", rule.reload.last_error
  end

  test "a webhook's host is looked up before the write begins, and only for a member who may change the rules" do
    open = []
    previous = Webhooks::Address.resolver
    Webhooks::Address.resolver = ->(_) { open << Rule.connection.open_transactions; [ "93.184.216.34" ] }
    outside = Rule.connection.open_transactions # the test's own
    given = { trigger: "created", action: "webhook", url: "https://hooks.example/a" }
    rule = create_rule(@table, given)
    assert Rules::Edit.new(members(:owner), @table).update(rule, given.merge(url: "https://hooks.example/b").stringify_keys).ok?
    assert_equal [ outside, outside ], open

    assert_raises(Access::Denied) { Rules::Edit.new(members(:viewer), @table).create(given.stringify_keys) }
    assert_equal 2, open.size
  ensure
    Webhooks::Address.resolver = previous
  end
end

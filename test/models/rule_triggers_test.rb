require "test_helper"

# "A date arrives" (M12), what breaks a rule, and "call a webhook".
class RuleTriggersTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @due = add_field(@table, "Due", "date")
    @write = Rows::Write.new(members(:owner))
  end

  def set_due(row, date) = @write.update(Page.find(row.id), { @due.key => date })

  def check_dates
    RuleDatesJob.perform_now
    run_rules
  end

  test "a date arrives: once per row per date value, again for a new future value, never for dates before the rule" do
    travel_to Time.utc(2026, 11, 29, 9) do
      set_due(@jobs.fence, "2026-11-20") # already past when the rule is made
      @rule = create_rule(@table, trigger: "date", date_field: @due.key, offset_days: "1", offset_side: "before",
        action: "notify", notify: "member:#{members(:editor).id}", message: "{Name} is due {Due}")
      assert_equal "1 day before Due, notify Eddie Editor", @rule.sentence
      set_due(@jobs.roof, "2026-12-01")
      check_dates
      assert_empty runs_of(@rule), "nothing has arrived yet; the past date never fires"
    end

    travel_to Time.utc(2026, 11, 30, 9) do
      check_dates
      check_dates # an hour later, the same day: no second run
      assert_equal [ @jobs.roof.id ], runs_of(@rule).pluck(:row_id)
      assert_equal "Roof is due 2026-12-01", Notification.where(member: members(:editor), kind: "rule").sole.message
    end

    travel_to Time.utc(2026, 12, 2, 9) do
      set_due(@jobs.roof, "2026-12-05")
      check_dates
      assert_equal 1, runs_of(@rule).count, "the new date has not arrived"
    end

    travel_to Time.utc(2026, 12, 4, 9) do
      check_dates
      assert_equal 2, runs_of(@rule).count, "the new date fires once more"
      set_due(@jobs.roof, "2026-12-01")
      check_dates
      assert_equal 2, runs_of(@rule).count, "a date that fired before never fires again"
    end
  end

  # M15: the zone is a workspace setting; changing it moves when a date arrives.
  test "a date arrives by the workspace's time zone setting, and moves when an owner changes it" do
    travel_to Time.utc(2026, 11, 30, 9) do
      @rule = create_rule(@table, name: "Due tomorrow", trigger: "date", date_field: @due.key, action: "notify", notify: "member:#{members(:editor).id}")
      set_due(@jobs.roof, "2026-12-01")
    end
    travel_to Time.utc(2026, 11, 30, 20) do # 05:00 on 1 December in Tokyo, still 30 November in UTC
      check_dates
      assert_empty runs_of(@rule), "in UTC the 1st has not arrived"
      assert Workspace.current.change_time_zone("Asia/Tokyo", by: members(:owner))
      check_dates
      assert_equal [ @jobs.roof.id ], runs_of(@rule).pluck(:row_id), "in Tokyo it has"
    end
  end

  test "a date with a time counts by its day in the workspace's time zone" do
    stamp = add_field(@table, "Visit", "date", { "include_time" => true })
    travel_to Time.utc(2026, 11, 29, 12) do
      rule = create_rule(@table, trigger: "date", date_field: stamp.key, action: "set_field", set_field: @jobs.status.key, set_value: "Done")
      @write.update(Page.find(@jobs.roof.id), { stamp.key => "2026-11-30T02:00:00Z" }) # still the 29th in New York
      @write.update(Page.find(@jobs.fence.id), { stamp.key => "2026-11-29T15:00:00Z" })
      with_zone("America/New_York") { check_dates }
      assert_equal [ @jobs.roof.id, @jobs.fence.id ].sort, runs_of(rule).pluck(:row_id).sort
      assert_equal "When Visit arrives, set Status to Done", rule.sentence
    end
  end

  test "deleting a field a rule names switches it off with a sentence; changing the rule switches it on" do
    paid = add_field(@table, "Paid", "checkbox")
    rule = create_rule(@table, name: "Paid when done", trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done",
      action: "set_field", set_field: paid.key, set_value: "true")
    shape = Fields::Shape.new(members(:owner), @table)
    assert_equal [ "Paid when done" ], Rules::Breaks.names(paid, Access.new(members(:owner))), "the warning before the delete names it"
    assert shape.delete(paid).ok?

    rule.reload
    assert_not rule.enabled?
    assert_equal "Switched off: the field Paid was deleted, and this rule used it. Change the rule and it switches on again.", rule.disabled_reason
    assert_equal [ "A field this rule names was deleted. Change the rule to choose another." ], Rules::Edit.new(members(:owner), @table).switch_on(rule).problems

    other = add_field(@table, "Billed", "checkbox")
    result = Rules::Edit.new(members(:editor), @table).update(rule, { "trigger" => "changed", "watch_field" => @jobs.status.key, "op" => "is",
      "value" => "Done", "action" => "set_field", "set_field" => other.key, "set_value" => "true", "name" => "Paid when done" })
    assert result.ok?, result.problems.to_sentence
    assert result.rule.reload.enabled?
    assert_equal members(:editor), result.rule.created_by, "saving it makes it the editor's"
  end

  test "retyping a field, deleting a choice it compares with, deactivating the member it notifies: each switches it off" do
    note = ->(**settings) { create_rule(@table, trigger: "created", action: "notify", notify: "member:#{members(:editor).id}", **settings) }
    retyped = create_rule(@table, trigger: "changed", watch_field: @jobs.price.key, op: ">", value: "10", action: "notify", notify: "member:#{members(:owner).id}")
    compared = create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done", action: "notify", notify: "member:#{members(:owner).id}")
    other_choice = create_rule(@table, trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Open", action: "notify", notify: "member:#{members(:owner).id}")
    notifying = note.call(message: "hello")
    shape = Fields::Shape.new(members(:owner), @table)

    assert shape.retype(@jobs.price, type: "text").ok?
    assert shape.update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "Open" } ]).ok?
    assert members(:editor).deactivate

    assert_equal "Switched off: Price changed from currency to text, so what this rule says about it may no longer fit. Change the rule and it switches on again.",
      retyped.reload.disabled_reason
    assert_equal "Switched off: the choice Done of Status was deleted, and this rule used it. Change the rule and it switches on again.", compared.reload.disabled_reason
    assert other_choice.reload.enabled?, "a rule on a choice that stays is left alone"
    assert_equal "Switched off: Eddie Editor, whom it notifies, was deactivated. Choose another member and it switches on again.", notifying.reload.disabled_reason
  end

  test "call a webhook: signed with the rule's secret, through the delivery machinery, and never to a private address" do
    listener = WebhookListener.new
    refused = Rules::Edit.new(members(:editor), @table).create("trigger" => "created", "action" => "webhook", "url" => listener.url)
    assert_match(/\A127\.0\.0\.1 is at 127\.0\.0\.1, a private address on this machine's network\. An owner can allow private addresses for this rule\.\z/, refused.problems.sole)
    sneaky = Rules::Edit.new(members(:editor), @table).create("trigger" => "created", "action" => "webhook", "url" => listener.url, "allow_private" => "1")
    assert_equal [ "Only an owner can let a rule reach a private address." ], sneaky.problems

    result = Rules::Edit.new(members(:owner), @table).create("trigger" => "created", "action" => "webhook", "url" => listener.url, "allow_private" => "1")
    assert result.ok?, result.problems.to_sentence
    assert_match(/\Awhsec_/, result.secret)
    perform_enqueued_jobs { @write.create(@table, @jobs.name.key => "Shed") }
    run_rules
    received = listener.next_request
    body = JSON.parse(received.body)
    assert_equal [ "rule.fired", result.rule.label, "Shed" ], [ body["event"], body.dig("rule", "name"), body.dig("row", "title") ]
    assert_equal Webhooks::Secrets.signature(result.secret, received.body), received.headers["x-datum-signature"]
    run = runs_of(result.rule).sole
    assert_equal "delivered", run.delivery.state

    # Its address is checked again when it runs: a host that now resolves to a private address is refused.
    made = resolving("hooks.example.test" => [ "93.184.216.34" ]) do
      Rules::Edit.new(members(:owner), @table).create("trigger" => "created", "action" => "webhook", "url" => "http://hooks.example.test/x")
    end
    assert made.ok?, made.problems.to_sentence
    resolving("hooks.example.test" => [ "10.0.0.5" ]) do
      @write.create(@table, @jobs.name.key => "Barn")
      run_rules
    end
    assert_equal [ "failed", "hooks.example.test is at 10.0.0.5, a private address on this machine's network. An owner can allow private addresses for this rule." ],
      runs_of(made.rule).last.then { [ it.state, it.message ] }
  ensure
    listener&.close
  end

  private
    def with_zone(name)
      previous = ENV["DATUM_TIME_ZONE"]
      ENV["DATUM_TIME_ZONE"] = name
      yield
    ensure
      ENV["DATUM_TIME_ZONE"] = previous
    end
end

require "test_helper"

# A rule whose webhook calls are held since a restore (Datum::Restore marks
# it calls_held): it stays on, calls nothing and says so, whatever is saved,
# until a person presses "Turn calls back on".
class RuleCallsHeldTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @listener = WebhookListener.new
    @rule = create_rule(@table, webhook)
    hold(@rule)
  end

  teardown { @listener.close }

  def webhook(url: @listener.url, **more) = { "trigger" => "created", "action" => "webhook", "url" => url, "allow_private" => "1", **more.stringify_keys }

  # As the restore does, in SQL.
  def hold(rule)
    Rule.connection.execute("UPDATE rules SET action_settings = json_set(action_settings, '$.calls_held', json('true')) WHERE id = #{rule.id}")
    rule.reload
  end

  def add_row(name) = Rows::Write.new(members(:owner)).create(@table, { @jobs.name.key => name }).row

  def settle
    run_rules
    DeliverWebhooksJob.perform_now # the minute's sweep
    perform_enqueued_jobs(only: DeliverWebhooksJob)
  end

  test "a held rule stays on and queues no call, for a run waiting since before, a new row or Run now, and says why" do
    waiting = add_row("Before")
    settle
    add_row("After")
    settle
    run = Rules::Edit.new(members(:owner), @table).run_now(@rule, waiting)

    assert_equal 0, Delivery.count
    assert_equal [ [ "skipped", Rules::Actions::Webhook::HELD ] ] * 3, @rule.runs.pluck(:state, :message)
    assert_equal "skipped", run.state
    assert_equal [ true, 0, 3 ], [ @rule.reload.enabled?, @rule.failures_in_a_row, @rule.skipped_count ]
    assert_nil @listener.next_request(timeout: 0.2)
  end

  test "other rules, and a rule made since, are not held" do
    @rule.destroy!
    create_rule(@table, trigger: "created", action: "set_field", set_field: @jobs.price.key, set_value: "5")
    create_rule(@table, webhook)
    row = add_row("New")
    settle
    assert_equal "5.0", Page.find(row.id).values[@jobs.price.key].to_f.to_s
    assert_equal "rule.fired", JSON.parse(@listener.next_request.body)["event"]
  end

  test "saving a held rule keeps the hold: a new address, another action and back, off and on, and through the API" do
    edit = Rules::Edit.new(members(:owner), @table)
    assert edit.update(@rule, webhook(url: @listener.url("/other"))).ok?
    assert @rule.reload.calls_held?

    assert edit.update(@rule, "trigger" => "created", "action" => "notify", "notify" => "member:#{members(:owner).id}", "message" => "Hi").ok?
    assert_not @rule.reload.calls_held?, "it calls nothing to hold"
    assert edit.update(@rule, webhook).ok?
    assert @rule.reload.calls_held?

    assert edit.switch_off(@rule).ok?
    assert edit.switch_on(@rule).ok?
    assert @rule.reload.calls_held?

    api = Api::Rules.new(members(:owner))
    saved = api.update(@rule.id, webhook(allow_private: true))["data"]
    assert_equal [ true, false ], [ saved["calls_held"], saved["action_settings"].key?("calls_held") ]
    assert api.switch(@rule.id, { "enabled" => true })["data"]["calls_held"]
    refused = assert_raises(Api::Error) { api.update(@rule.id, webhook(allow_private: true, calls_held: false)) }
    assert_match "calls_held", refused.message
    assert @rule.reload.calls_held?
  end

  test "Turn calls back on is pressed on the rule's page; the next run calls, and nothing held is sent" do
    add_row("Held")
    settle
    sign_in_as members(:owner)
    get page_rules_path(@table)
    assert_select ".rule__problem", text: "Webhook calls are held since a restore"
    get page_rule_path(@table, @rule)
    assert_select "form[action=?] button", page_rule_hold_path(@table, @rule), text: "Turn calls back on"

    delete page_rule_hold_path(@table, @rule)
    follow_redirect!
    assert_select ".flash", text: "The rule's webhook calls are back on."
    assert_select "button", text: "Turn calls back on", count: 0
    assert_equal [ false, true ], [ @rule.reload.calls_held?, @rule.action_settings.key?("url") ]

    add_row("Sent")
    settle
    assert_equal "Sent", JSON.parse(@listener.next_request.body).dig("row", "title")
    assert_nil @listener.next_request(timeout: 0.2)
  end

  test "only those who may change the rule turn its calls back on, and only an owner for a private address" do
    sign_in_as members(:viewer)
    delete page_rule_hold_path(@table, @rule)
    assert_response :not_found
    assert @rule.reload.calls_held?

    sign_in_as members(:editor)
    get page_rule_path(@table, @rule)
    assert_select "button", text: "Turn calls back on", count: 0
    assert_select ".flash", text: /only an owner can turn them back on/
    delete page_rule_hold_path(@table, @rule)
    follow_redirect!
    assert_select ".flash", text: Rules::Edit::OWNER_RESUMES
    assert @rule.reload.calls_held?

    @rule.update!(action_settings: @rule.action_settings.merge("allow_private" => false))
    delete page_rule_hold_path(@table, @rule)
    assert_not @rule.reload.calls_held?
  end
end

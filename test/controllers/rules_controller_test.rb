require "test_helper"

# The rule screen (M12), as a member reaches it: building a rule in plain
# words, switching it, running it now on a row, its last runs; and who may
# not (a viewer, an editor of another table).
class RulesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @paid = add_field(@table, "Paid", "checkbox")
    sign_in_as members(:editor)
  end

  def paid_when_done = { trigger: "changed", watch_field: @jobs.status.key, op: "is", value: "Done", action: "set_field", set_field: @paid.key, set_value: "ticked" }

  test "an editor builds a rule in plain words, and it runs when its trigger fires" do
    get page_path(@table)
    assert_select "a[href=?]", page_rules_path(@table), text: "Rules"

    post page_rules_path(@table), params: { rule: paid_when_done }
    rule = Rule.last
    assert_redirected_to page_rule_path(@table, rule)
    follow_redirect!
    assert_select "h1", "When Status becomes Done, set Paid to Yes"
    assert_equal members(:editor), rule.created_by

    patch page_values_path(@jobs.roof, format: :json), params: { values: { @jobs.status.key => "Done" } }, as: :json
    assert_response :success
    perform_enqueued_jobs(only: RunRulesJob)
    assert_equal true, Page.find(@jobs.roof.id).values[@paid.key]

    get page_rule_path(@table, rule)
    assert_select ".rule-run--ran", text: /Ran · Roof.*Set Paid to Yes\./m
    get page_activity_path(@jobs.roof)
    assert_includes response.body, "Rule: #{rule.label} ticked Paid"
  end

  test "a refused rule shows the form again with what was typed and the sentence" do
    post page_rules_path(@table), params: { rule: paid_when_done.merge(value: "Maybe", name: "My rule") }
    assert_response :unprocessable_entity
    assert_select ".flash--alert li", "Status has no choice called Maybe."
    assert_select "input[name='rule[value]'][value=Maybe]"
    assert_select "input[name='rule[name]'][value='My rule']"
    assert_equal 0, Rule.count
  end

  test "switching off and on, deleting, and run now on a row" do
    rule = create_rule(@table, paid_when_done, member: members(:editor))
    patch page_rule_switch_path(@table, rule), params: { switch: "off" }
    assert_not rule.reload.enabled?
    assert_equal "Switched off by Eddie Editor.", rule.disabled_reason

    post page_rule_runs_path(@table, rule), params: { row: "fence" }
    assert_redirected_to page_rule_path(@table, rule)
    assert_equal "Ran on Fence: Set Paid to Yes.", flash[:notice]
    assert_equal true, Page.find(@jobs.fence.id).values[@paid.key], "run now runs even while the rule is off"
    post page_rule_runs_path(@table, rule), params: { row: "Nothing like it" }
    assert_equal "Jobs has no row called Nothing like it.", flash[:alert]

    patch page_rule_switch_path(@table, rule), params: { switch: "on" }
    assert rule.reload.enabled?
    delete page_rule_path(@table, rule)
    assert_redirected_to page_rules_path(@table)
    assert_not Rule.exists?(rule.id)
  end

  test "a webhook rule's secret is shown once" do
    sign_in_as members(:owner)
    post page_rules_path(@table), params: { rule: { trigger: "created", action: "webhook", url: "http://127.0.0.1:9/hook", allow_private: "1" } }
    follow_redirect!
    secret = css_select(".link-box input").first["value"]
    assert_match(/\Awhsec_/, secret)
    assert_equal secret, Rule.last.signing_secret
    get page_rule_path(@table, Rule.last)
    assert_select ".link-box", false, "not shown again"
  end

  test "a viewer sees nothing of rules, and an editor of another table cannot touch this table's rules" do
    rule = create_rule(@table, paid_when_done)
    sign_in_as members(:viewer)
    get page_path(@table)
    assert_select "a[href=?]", page_rules_path(@table), false
    [ -> { get page_rules_path(@table) }, -> { get page_rule_path(@table, rule) },
      -> { post page_rules_path(@table), params: { rule: paid_when_done } },
      -> { patch page_rule_path(@table, rule), params: { rule: paid_when_done } },
      -> { patch page_rule_switch_path(@table, rule), params: { switch: "off" } },
      -> { post page_rule_runs_path(@table, rule), params: { row: "Roof" } },
      -> { delete page_rule_path(@table, rule) } ].each do |request|
      request.call
      assert_response :not_found
    end

    other = Page.add_table(created_by: members(:owner), title: "Crews")
    Sharing.new(members(:owner), Page.find(@table.id)).restrict # Jobs: the owner only
    sign_in_as members(:editor)
    get page_rules_path(other)
    assert_response :success, "the editor's own table"
    get page_rules_path(@table)
    assert_response :not_found
    patch page_rule_switch_path(other, rule), params: { switch: "off" }
    assert_response :not_found, "a rule named under another table"
    assert rule.reload.enabled?
    assert_equal 1, Rule.count
  end

  test "a paste of 500 rows with a rule on create returns at once; the runs are queued for one job" do
    create_rule(@table, trigger: "created", action: "notify", notify: "member:#{members(:owner).id}", message: "{Name}")
    rows = Array.new(500) { { values: { @jobs.name.key => "Job #{it}" } } }
    assert_enqueued_jobs 1, only: RunRulesJob do
      patch page_cells_path(@table, format: :json), params: { add: rows }, as: :json
    end
    assert_response :success
    assert_equal 500, RuleRun.where(state: "queued").count
    assert_equal 0, Notification.where(kind: "rule").count, "nothing ran in the request"
  end

  test "deleting or retyping a field warns first that the rules naming it switch off" do
    create_rule(@table, paid_when_done.merge(name: "Paid when done"))
    get edit_page_field_path(@table, @paid)
    assert_includes response.body, "The rule Paid when done uses it and will be switched off."
    get edit_page_field_path(@table, @paid, format: :json)
    assert_equal [ "Paid when done" ], response.parsed_body["rules"]
    get edit_page_field_retype_path(@table, @jobs.status, format: :json), params: { type: "text" }
    assert_equal [ "Paid when done" ], response.parsed_body["rules"]
    get edit_page_field_retype_path(@table, @jobs.status), params: { type: "text" }
    assert_includes response.body, "The rule Paid when done uses it and will be switched off."
  end

  test "a save from a form opened before someone else's change answers 409 and keeps what was typed" do
    rule = create_rule(@table, paid_when_done, member: members(:editor))
    get page_rule_path(@table, rule)
    version = css_select("input[name='rule[version]']").first["value"]
    @write = Rows::Write.new(members(:owner))
    @write.update(Page.find(@jobs.roof.id), { @jobs.status.key => "Done" }) # a run does not change the version
    perform_enqueued_jobs(only: RunRulesJob)
    assert_equal version, rule.reload.version
    Rules::Edit.new(members(:owner), @table).switch_off(rule)

    patch page_rule_path(@table, rule), params: { rule: paid_when_done.merge(version: version, name: "Mine") }
    assert_response :conflict
    assert_includes response.body, "Someone changed this rule since you opened it"
    assert_select "input[name='rule[name]'][value=Mine]"
    assert_not rule.reload.enabled?, "nothing was saved"
    patch page_rule_path(@table, rule), params: { rule: paid_when_done.merge(version: css_select("input[name='rule[version]']").first["value"], name: "Mine") }
    assert_redirected_to page_rule_path(@table, rule)
    assert_equal [ "Mine", true ], [ rule.reload.name, rule.enabled? ]
  end

  test "settings of the wrong shape are 422 with a sentence, never a 500" do
    rule = create_rule(@table, paid_when_done, member: members(:editor))
    [ ->(body) { post page_rules_path(@table), params: body }, ->(body) { patch page_rule_path(@table, rule), params: body } ].each do |send_it|
      [ "rule=abc", "rule[]=x", "rule[trigger][]=created&rule[action]=set_field" ].each do |body|
        send_it.call(body)
        assert_response :unprocessable_entity, body
        assert_select ".flash--alert li"
      end
    end
    assert_equal 1, Rule.count
  end
end

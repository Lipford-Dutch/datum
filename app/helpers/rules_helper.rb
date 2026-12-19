# The rule screen's form (M12): the choices each select offers, read from
# Rules::Settings so the form offers only what saving would take.
module RulesHelper
  TRIGGER_WORDS = { "created" => "a row is added", "changed" => "a field changes to a value", "date" => "a date arrives" }.freeze
  ACTION_WORDS = { "set_field" => "set a field", "notify" => "notify a member", "webhook" => "call a webhook" }.freeze
  STATE_WORDS = { "queued" => "Waiting", "running" => "Running", "ran" => "Ran", "skipped" => "Skipped", "failed" => "Failed" }.freeze

  # Each field the rule may watch, with its operators and its choices for the builder.
  def rule_watch_options(settings)
    settings.watchable.map do |field|
      [ field.name, field.key, { data: { operators: field.value_type.rule_operators.join(" "), choices: rule_choices_id(field) } } ]
    end
  end

  def rule_operator_options
    ops = Field::TYPES.flat_map { Field.type_class(it).rule_operators }.uniq
    ops.map { [ Rules::Sentence.operator_words(it), it ] }
  end

  # The datalists of choices a value can name: a select's choices, a checkbox's two states.
  def rule_choice_lists(settings)
    settings.watchable.select { it.type.in?(%w[single_select multi_select checkbox]) }.map do |field|
      names = field.type == "checkbox" ? %w[ticked unticked] : field.value_type.choices.map { it["name"] }
      content_tag(:datalist, safe_join(names.map { tag.option(value: it) }), id: rule_choices_id(field))
    end.then { safe_join(it) }
  end

  def rule_choices_id(field) = (field.type.in?(%w[single_select multi_select checkbox]) ? "rule-choices-#{field.key}" : "")

  # Who "notify a member" can name: the members who may view the table, and each person field's member.
  def rule_notify_options(table, settings, selected)
    members = Access.members_who_may_view(table).includes(:owner).order(:name).limit(500).map { [ it.label, "member:#{it.id}" ] }
    people = settings.people.map { [ "the member in #{it.name}", "field:#{it.key}" ] }
    grouped_options_for_select({ "Members" => members, "Person fields" => people }.reject { |_, list| list.empty? }, selected)
  end

  def rule_run_state(run) = STATE_WORDS.fetch(run.state, run.state)

  # What came of a webhook run's delivery, as the webhook screen says it.
  def rule_delivery_state(delivery)
    case delivery.state
    when "delivered" then "Delivered (#{delivery.last_status})"
    when "pending" then delivery.attempts.zero? ? "Waiting to send" : "Will try again: #{delivery.last_error || delivery.last_status}"
    when "sending" then "Sending"
    when "failed" then "Gave up: #{delivery.last_error || delivery.last_status}"
    else delivery.state.capitalize
    end
  end

  def rule_counts(rule)
    parts = [ pluralize(rule.runs_count, "run") ]
    parts << "#{rule.failures_count.to_fs(:delimited)} failed" if rule.failures_count.positive?
    parts << "#{rule.skipped_count.to_fs(:delimited)} skipped" if rule.skipped_count.positive?
    parts.join(" · ")
  end

  # The warning before a field is deleted or retyped: the rules that name it switch off.
  def rules_switched_off(names)
    return if names.empty?

    "The #{names.one? ? "rule" : "rules"} #{names.to_sentence} #{names.one? ? "uses" : "use"} it and will be switched off."
  end
end

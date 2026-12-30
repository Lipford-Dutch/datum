# Table automation rules through the API (v0.2.0), wired to Rules::Edit.
# Fields can be named by key or name; hidden-table field values are redacted
# through Computed::Sources. Reading a rule needs what changing it does (edit
# on its table), as on the Rules screen: its settings hold a webhook's URL.
class Api::Rules < Api::Base
  SETTINGS = %w[name trigger action runs_per_hour watch_field op value date_field offset_days offset_side offset set_field set_value notify message url allow_private signing_format version].freeze

  def list(table_id, params)
    params = input(params).only!(%w[offset limit])
    table = find_table(:edit, table_id)
    paging = Api::Paging.new(params)
    scope = Rule.where(table_id: table.id).order(:id)
    rules = paging.page(scope).to_a
    paging.list(rules.map { serialize(it) }, scope.count)
  end

  def read(id)
    { "data" => serialize(find_rule(id)) }
  end

  def create(table_id, params)
    table = find_table(:edit, table_id)
    given = resolve_settings(table, params)
    result = Rules::Edit.new(member, table).create(given)
    refuse!(result.problems) unless result.ok?

    data = serialize(result.rule.reload)
    data["secret"] = result.secret if result.secret
    { "data" => data }
  end

  def update(id, params)
    rule = find_rule(id)
    given = resolve_settings(rule.table, params)
    result = Rules::Edit.new(member, rule.table).update(rule, given)
    raise Api::Error.invalid(result.problems, status: 409) if result.conflict
    refuse!(result.problems) unless result.ok?

    data = serialize(result.rule.reload)
    data["secret"] = result.secret if result.secret
    { "data" => data }
  end

  def switch(id, params)
    rule = find_rule(id)
    params = input(params).only!(%w[enabled])
    enabled = params.boolean("enabled", required: true)
    edit = Rules::Edit.new(member, rule.table)
    result = enabled ? edit.switch_on(rule) : edit.switch_off(rule)
    refuse!(result.problems) unless result.ok?

    { "data" => serialize(result.rule.reload) }
  end

  def delete(id)
    rule = find_rule(id)
    result = Rules::Edit.new(member, rule.table).destroy(rule)
    refuse!(result.problems) unless result.ok?

    { "data" => { "id" => rule.id, "deleted" => true } }
  end

  private
    def find_rule(id)
      rule = Rule.find_by(id: id) if record_id?(id)
      message = "There is no such rule, or you do not have access to it."
      raise Api::Error.not_found(message) unless rule

      table = Page.find_by(id: rule.table_id)
      raise Api::Error.not_found(message) unless table&.table? && access.allow?(:edit, table)

      rule.table = table
      rule
    end

    def resolve_settings(table, params)
      given = input(params).only!(SETTINGS).hash.dup
      refs = Api::FieldRefs.new(table.fields.to_a)
      %w[watch_field date_field set_field].each do |key|
        next unless given[key].is_a?(String) && given[key].present?

        given[key] = refs.find!(given[key]).key
      end
      if given.key?("allow_private")
        given["allow_private"] = input(given).boolean("allow_private") ? "1" : "0"
      end
      given
    end

    def serialize(rule)
      sources = Computed::Sources.new(access)
      trigger_settings = rule.trigger_settings.deep_dup
      if rule.trigger == "changed" && rule.trigger_field && !sources.allowed?(rule.trigger_field)
        trigger_settings.delete("value")
      end
      action_settings = rule.action_settings.except("calls_held")
      {
        "id" => rule.id,
        "table_id" => rule.table_id,
        "name" => rule.name,
        "trigger" => rule.trigger,
        "trigger_settings" => trigger_settings,
        "action" => rule.action,
        "action_settings" => action_settings,
        "calls_held" => rule.calls_held?, # read only: a person turns them back on, on the rule's screen
        "enabled" => rule.enabled?,
        "disabled_reason" => rule.disabled_reason,
        "runs_per_hour" => rule.runs_per_hour,
        "version" => rule.version,
        "created_at" => rule.created_at&.utc&.iso8601,
        "updated_at" => rule.updated_at&.utc&.iso8601
      }
    end
end

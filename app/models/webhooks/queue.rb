# Queues the deliveries for a row write (M11), called by Rows::Write inside
# the write's transaction once its values (recalculated ones included) are
# final: one Delivery per webhook listening to the table and the event, in
# that transaction, so a write rolled back sends nothing. After commit each
# webhook's one drain job (Webhook#drain_later) sends them.
#
# Each payload is frozen now: the event, the table, the row with its values
# (each type's JSON form, as the API reads it, for the webhook's owner: a
# value from a table they may not view is only a count), the fields that
# changed with old and new values, and who did it. A webhook whose owner
# may no longer view the table sends nothing for it.
class Webhooks::Queue
  EVENTS = { created: "row.created", restored: "row.created", changed: "row.updated", trashed: "row.deleted" }.freeze

  def initialize(member, form: nil, rule: nil)
    @member = member
    @form = form
    @rule = rule
  end

  # event: :created, :restored, :changed or :trashed. changes: { row id =>
  # { key => [old, new] } } (stored values), for :changed.
  def rows(event, table, rows, fields, changes: {})
    name = EVENTS[event] or return
    return if rows.empty?

    hooks = Webhook.listening(table, name)
    return if hooks.empty?

    queued = hooks.select { |hook| queue(hook, name, event, table, rows, fields, changes).any? }
    ActiveRecord.after_all_transactions_commit { queued.each(&:drain_later) } if queued.any?
  end

  private
    def queue(hook, name, event, table, rows, fields, changes)
      access = Access.new(hook.created_by)
      return [] unless access.allow?(:view, table)

      json = Api::Json.new(access)
      by_key = fields.index_by(&:key)
      reading = json.rows(rows, fields)
      now = Time.current
      table_data = { "id" => table.id, "title" => table.title, "url" => json.page_url(table) }.compact
      entries = rows.zip(reading).map do |row, values|
        payload = {
          "event" => name, "table" => table_data,
          "row" => values, "changes" => changed(changes[row.id] || {}, by_key, json, row), "by" => actor(json),
          "restored" => (true if event == :restored)
        }.compact
        { webhook_id: hook.id, url: hook.url, allow_private: hook.allow_private, signing_format: hook.signing_format,
          event: name, payload: payload, state: "pending", created_at: now, updated_at: now }
      end
      Delivery.insert_all(entries, returning: %w[id]).rows.flatten
    end

    # { key => { name, old, new } } in each type's JSON form; a value from a
    # table the webhook's owner may not view is left out, as in the row.
    def changed(changes, by_key, json, row)
      shown = Computed::Sources.new(json.access)
      changes.filter_map do |key, (old, new)|
        field = by_key[key]
        next unless field && shown.allowed?(field)

        type = field.value_type
        [ key, { "name" => field.name, "old" => type.json(old), "new" => type.json(new) } ]
      end.to_h
    end

    def actor(json)
      return json.member(@member) if @member
      return { "kind" => "form", "name" => @form.name } if @form
      return { "kind" => "rule", "id" => @rule.id, "name" => @rule.label(access: json.access) } if @rule

      nil
    end
end

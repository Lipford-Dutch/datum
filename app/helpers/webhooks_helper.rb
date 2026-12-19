# M11: the Webhooks screens.
module WebhooksHelper
  # Names only the tables the reader may see; the others are counted (#54:
  # editors see webhooks owners made).
  def webhook_summary(webhook)
    tables = webhook.table_ids.nil? ? "every table" : webhook_tables(webhook)
    private_note = webhook.allow_private ? " · private addresses allowed" : ""
    signing_note = webhook.standard_webhooks? ? " · Standard Webhooks" : ""
    "#{webhook.events.join(", ")} on #{tables}#{private_note}#{signing_note} · #{webhook.switched_on? ? "on" : "off"}"
  end

  def webhook_tables(webhook)
    reader = Access.new(Current.member)
    shown, hidden = webhook.tables.partition { reader.allow?(:view, it) }
    names = shown.map(&:name)
    names << pluralize(hidden.size, hidden.size == shown.size + hidden.size ? "table" : "other table") if hidden.any?
    names.to_sentence.presence || "no table"
  end

  def delivery_state(delivery)
    case delivery.state
    when "delivered" then "delivered"
    when "failed" then "failed, given up after #{pluralize(delivery.attempts, "try")}"
    when "stopped" then "stopped: the webhook is off"
    when "sending" then "sending"
    else delivery.next_attempt_at ? "waiting to try again at #{Clock.local(delivery.next_attempt_at).strftime("%H:%M")}" : "waiting"
    end
  end
end

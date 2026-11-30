# M11: the Webhooks screens.
module WebhooksHelper
  def webhook_summary(webhook)
    tables = webhook.table_ids.nil? ? "every table" : webhook.tables.map(&:name).to_sentence.presence || "no table"
    private_note = webhook.allow_private ? " · private addresses allowed" : ""
    "#{webhook.events.join(", ")} on #{tables}#{private_note} · #{webhook.switched_on? ? "on" : "off"}"
  end

  def delivery_state(delivery)
    case delivery.state
    when "delivered" then "delivered"
    when "failed" then "failed, given up after #{pluralize(delivery.attempts, "try")}"
    when "stopped" then "stopped: the webhook is off"
    when "sending" then "sending"
    else delivery.next_attempt_at ? "waiting to try again at #{delivery.next_attempt_at.utc.strftime("%H:%M")}" : "waiting"
    end
  end
end

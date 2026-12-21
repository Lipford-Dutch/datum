# Webhooks through the API (v0.2.0): listing, reading, creating, updating,
# deleting and pinging webhooks. Same permissions as the web UI: editors and
# owners manage webhooks; only owners may allow private addresses or modify
# webhooks that allow private addresses.
class Api::Webhooks < Api::Base
  SETTINGS = %w[url events table_ids allow_private signing_format].freeze
  OWNERS_ONLY = "Only an owner can change a webhook an owner made.".freeze

  def list(params)
    require_editor!
    params = input(params).only!(%w[offset limit])
    paging = Api::Paging.new(params)
    scope = Webhook.order(:id)
    hooks = paging.page(scope).to_a
    paging.list(hooks.map { serialize(it) }, scope.count)
  end

  def read(id)
    require_editor!
    { "data" => serialize(find_webhook(id)) }
  end

  def create(params)
    require_editor!
    params = input(params).only!(%w[url events table_ids allow_private signing_format])
    attrs = {
      created_by: member,
      url: params.string("url", required: true),
      events: params.key?("events") ? params.list("events", required: true) : Webhook::EVENTS.dup,
      table_ids: params.key?("table_ids") && !params["table_ids"].nil? ? params.list("table_ids", required: true) : nil,
      allow_private: params.boolean("allow_private") || false,
      signing_format: params.key?("signing_format") ? params.string("signing_format", required: true) : "datum"
    }
    webhook = Webhook.new(attrs)
    refuse!(webhook.errors.full_messages.map { "#{it}." }) unless webhook.save

    { "data" => serialize(webhook).merge("secret" => webhook.secret) }
  end

  def update(id, params)
    require_editor!
    params = input(params).only!(%w[url events table_ids allow_private signing_format enabled])
    webhook = find_webhook(id, edit: true)
    if SETTINGS.any? { params.key?(it) }
      # What it sends is decided by its maker's access: an editor may not repoint an owner's
      # webhook, and whoever changes what it sends or where becomes its maker (as a rule does).
      refuse!([ OWNERS_ONLY ]) if webhook.created_by&.owner? && !member.owner?
      webhook.created_by = member
    end
    webhook.url = params.string("url", required: true) if params.key?("url")
    webhook.events = params.list("events", required: true) if params.key?("events")
    if params.key?("table_ids")
      webhook.table_ids = params["table_ids"].nil? ? nil : params.list("table_ids", required: true)
    end
    if params.key?("allow_private")
      allow_private = params.boolean("allow_private", required: true)
      refuse!([ "Only an owner can let a webhook reach a private address." ]) if allow_private && !member.owner?
      webhook.allow_private = allow_private
    end
    webhook.signing_format = params.string("signing_format", required: true) if params.key?("signing_format")
    refuse!(webhook.errors.full_messages.map { "#{it}." }) unless webhook.save

    if params.key?("enabled")
      if params.boolean("enabled", required: true)
        refuse!([ Webhook::NO_TABLES ]) unless webhook.switch_on!
      else
        webhook.switch_off!("Switched off by #{member.label}.")
      end
    end
    { "data" => serialize(webhook.reload) }
  end

  def delete(id)
    require_editor!
    webhook = find_webhook(id, edit: true)
    webhook.destroy!
    { "data" => { "id" => webhook.id, "deleted" => true } }
  end

  def ping(id)
    require_editor!
    webhook = find_webhook(id, edit: true)
    now = Time.current
    payload = JSON.generate({
      "event" => "webhook.ping",
      "webhook_id" => webhook.id,
      "sent_at" => now.utc.iso8601
    })
    headers = Webhooks::Secrets.headers(
      secret: webhook.signing_secret, event: "webhook.ping",
      delivery_id: "msg_ping_#{SecureRandom.hex(8)}", timestamp: now.to_i,
      body: payload, signing_format: webhook.signing_format
    )
    result = Webhooks::Request.new(webhook.url, allow_private: webhook.allow_private?).post(payload, headers)
    {
      "data" => {
        "webhook_id" => webhook.id,
        "ok" => result.ok?,
        "status" => result.status,
        "error" => result.error,
        "duration_ms" => result.duration_ms
      }
    }
  end

  private
    def require_editor!
      raise Api::Error.not_found unless member.editor?
    end

    def find_webhook(id, edit: false)
      webhook = Webhook.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
      raise Api::Error.not_found("There is no such webhook, or you do not have access to it.") unless webhook
      # One the member may read but not change is said so, not hidden.
      refuse!([ OWNERS_ONLY ]) if edit && !webhook.changeable_by?(member)

      webhook
    end

    def serialize(webhook)
      {
        "id" => webhook.id,
        "url" => webhook.url,
        "events" => webhook.events,
        "table_ids" => webhook.table_ids,
        "allow_private" => webhook.allow_private?,
        "signing_format" => webhook.signing_format,
        "enabled" => webhook.switched_on?,
        "disabled_reason" => webhook.disabled_reason,
        "created_at" => webhook.created_at&.utc&.iso8601,
        "updated_at" => webhook.updated_at&.utc&.iso8601
      }
    end
end

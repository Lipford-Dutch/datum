# "Call a webhook" (M12): a signed POST of the rule, the table and the row
# to the rule's URL, through M11's delivery machinery (Delivery.send_once)
# with all its protections: the address checked here and again before each
# send (no private addresses unless an owner allowed them), the body signed
# with the rule's own secret (X-Datum-Signature), retried with backoff, and
# each try logged on the delivery, which the rule's runs show. The row is
# read with the access of the member who made the rule, as a webhook's is
# with its owner's, so a value they may not see is only a count.
class Rules::Actions::Webhook
  EVENT = "rule.fired".freeze
  HELD = "No call made: webhook calls are held since a restore. “Turn calls back on” resumes them.".freeze

  def initialize(rule, row, run)
    @rule = rule
    @row = row
    @run = run
  end

  # [state, sentence]; raises Rules::Runner::Failed.
  def call
    return [ "skipped", HELD ] if @rule.calls_held?

    url = settings["url"]
    allow_private = settings["allow_private"] == true
    uri, = Webhooks::Address.check(url, allow_private: allow_private)
    access = Access.new(@rule.created_by)

    # Once per run: the delivery and the run's link to it are written together,
    # so a run done again after a crash finds it and sends nothing more.
    if (sent = RuleRun.where(id: @run.id).pick(:delivery_id))
      @run.delivery_id = sent
      return [ "ran", "Queued a delivery to #{uri.host}." ]
    end

    signing_format = settings["signing_format"] || "datum"
    delivery = Delivery.transaction do
      Delivery.send_once(url: url, secret: @rule.signing_secret, event: EVENT, payload: payload(access),
        allow_private: allow_private, signing_format: signing_format)
        .tap { RuleRun.where(id: @run.id).update_all(delivery_id: it.id) }
    end
    @run.delivery_id = delivery.id
    [ "ran", "Queued a delivery to #{uri.host}." ]
  rescue Webhooks::Address::Refused => refused
    raise Rules::Runner::Failed, self.class.refusal(refused)
  end

  # The address check's sentence, about a rule rather than a webhook.
  def self.refusal(refused)
    refused.message.sub("allow private addresses for this webhook", "allow private addresses for this rule")
  end

  private
    def settings = @rule.action_settings

    def payload(access)
      table = @rule.table
      json = Api::Json.new(access)
      table_data = { "id" => table.id, "title" => table.title, "url" => json.page_url(table) }.compact
      { "event" => EVENT, "rule" => { "id" => @rule.id, "name" => @rule.label(access: access) },
        "table" => table_data,
        "row" => json.row(@row, table.fields.to_a) }
    end
end

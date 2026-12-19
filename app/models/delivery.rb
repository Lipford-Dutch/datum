# One event to send (M11): to a webhook, or (for M12's rules) to a one-off
# URL with its own secret (Delivery.send_once). Queued in the write's
# transaction, so a write rolled back sends nothing; sent after commit by
# DeliverWebhooksJob, and tried again with backoff (RETRY_AFTER) until a day
# after it was queued. Each try is a DeliveryAttempt, listed for owners.
#
# The body is the payload frozen when queued, plus the delivery's id and
# the time of this try (sent_at, also X-Datum-Timestamp); it is signed with
# X-Datum-Signature: sha256=<HMAC-SHA256 of the body with the secret>, so a
# receiver can check it came from datum and refuse an old one replayed.
class Delivery < ApplicationRecord
  STATES = %w[pending sending delivered failed stopped].freeze
  RETRY_AFTER = [ 1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours, 12.hours ].freeze
  GIVE_UP_AFTER = 1.day
  STUCK_AFTER = 5.minutes # a try still "sending" this long ended with its process

  belongs_to :webhook, optional: true
  has_many :tries, -> { order(:created_at, :id) }, class_name: "DeliveryAttempt", dependent: :delete_all

  attribute :payload, :json

  scope :due, -> { where(state: "pending").where("next_attempt_at IS NULL OR next_attempt_at <= ?", Time.current) }

  # M12: a delivery to a URL that is not a webhook (a rule's "call a
  # webhook" action), queued in the caller's transaction like any other:
  #   Delivery.send_once(url:, secret:, event: "rule.fired", payload: { … })
  # It is signed with secret, checked by Webhooks::Address like a webhook's
  # URL (allow_private as the rule says), retried the same way, and sent
  # after the caller's transaction commits.
  def self.send_once(url:, secret:, event:, payload:, allow_private: false, signing_format: "datum")
    create!(url: url, secret_ciphertext: Webhooks::Secrets.encrypt(secret), allow_private: allow_private,
      signing_format: signing_format, event: event, payload: payload).tap(&:enqueue_after_commit)
  end

  # After the caller's transaction commits: its webhook's drain (one job per
  # webhook), or for a one-off URL a job for this delivery.
  def enqueue_after_commit
    id, hook = self.id, webhook
    ActiveRecord.after_all_transactions_commit { hook ? hook.drain_later : DeliverWebhooksJob.perform_later([ id ]) }
  end

  # Takes this delivery for one try, if it is due and no one else has: one
  # conditional UPDATE that marks it with this try's own claim, so two jobs
  # never send it at once. Answers the claim, or nil.
  def claim
    token = SecureRandom.hex(8)
    token if self.class.due.where(id: id).update_all(state: "sending", claim_token: token, updated_at: Time.current) == 1
  end

  # Sends it once under claim and records the try; schedules the next try,
  # gives up, or switches its webhook off, as the result calls for. If the
  # claim was taken back meanwhile (the sweep found the try stuck), its late
  # finish changes nothing.
  def attempt!(claim)
    reload
    now = Time.current
    body = JSON.generate(payload.merge("delivery" => id, "sent_at" => now.utc.iso8601))
    headers = Webhooks::Secrets.headers(
      secret: secret, event: event, delivery_id: id, timestamp: now.to_i, body: body, signing_format: effective_signing_format
    )
    result = Webhooks::Request.new(url, allow_private: allow_private).post(body, headers)
    finished = result.ok? ? delivered(claim, result) : failed(claim, result)
    return false unless finished

    tries.create!(webhook_id: webhook_id, status: result.status, error: result.error&.truncate(250), duration_ms: result.duration_ms, created_at: now)
    result.ok? ? webhook&.succeeded! : webhook&.failed!(result.error)
    # M12: a rule's delivery that finished tells its run (RuleRun.delivery_finished).
    RuleRun.delivery_finished(self) if webhook.nil? && reload.state.in?(%w[delivered failed])
    true
  end

  # Again, now (an owner's "Send again"), whatever came of it before.
  def send_again!
    update!(state: "pending", next_attempt_at: nil, claim_token: nil)
    enqueue_after_commit
  end

  # Whether member may see this delivery listed: it names a row of a table,
  # so only those who may view that table. One whose table is gone for good
  # names nothing they could open.
  def shown_to?(member)
    table = Page.find_by(id: payload&.dig("table", "id"), kind: "table")
    table.nil? || Access.new(member).allow?(:view, table)
  end

  def secret = webhook ? webhook.signing_secret : Webhooks::Secrets.decrypt(secret_ciphertext)

  def effective_signing_format = webhook ? webhook.signing_format : signing_format

  private
    # Each answers whether this try still held the delivery.
    def delivered(claim, result)
      held(claim).update_all(state: "delivered", attempts: attempts + 1, delivered_at: Time.current, last_status: result.status,
        last_error: nil, next_attempt_at: nil, claim_token: nil, updated_at: Time.current) == 1
    end

    def failed(claim, result)
      wait = RETRY_AFTER[attempts] || RETRY_AFTER.last
      give_up = created_at + GIVE_UP_AFTER < Time.current + wait
      done = held(claim).update_all(state: give_up ? "failed" : "pending", attempts: attempts + 1, last_status: result.status,
        last_error: result.error&.truncate(250), next_attempt_at: (Time.current + wait unless give_up), claim_token: nil, updated_at: Time.current) == 1
      # A one-off delivery is tried again by its own job; a webhook's by its drain (DeliverWebhooksJob).
      DeliverWebhooksJob.set(wait: wait).perform_later([ id ]) if done && !give_up && webhook.nil?
      done
    end

    def held(claim) = self.class.where(id: id, state: "sending", claim_token: claim)
end

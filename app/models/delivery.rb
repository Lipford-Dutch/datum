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
  def self.send_once(url:, secret:, event:, payload:, allow_private: false)
    create!(url: url, secret_ciphertext: Webhooks::Secrets.encrypt(secret), allow_private: allow_private, event: event, payload: payload).tap(&:enqueue_after_commit)
  end

  def enqueue_after_commit
    id = self.id
    ActiveRecord.after_all_transactions_commit { DeliverWebhooksJob.perform_later([ id ]) }
  end

  # Takes this delivery for one try, if it is due and no one else has: one
  # conditional UPDATE, so two jobs never send it twice at once.
  def claim
    self.class.due.where(id: id).update_all(state: "sending", updated_at: Time.current) == 1
  end

  # Sends it once and records the try; schedules the next, gives up, or
  # switches its webhook off, as the result calls for.
  def attempt!
    reload
    return release unless webhook.nil? || (webhook.switched_on? && webhook.within_rate?)

    now = Time.current
    body = JSON.generate(payload.merge("delivery" => id, "sent_at" => now.utc.iso8601))
    headers = { "X-Datum-Event" => event, "X-Datum-Delivery" => id.to_s, "X-Datum-Timestamp" => now.to_i.to_s,
                "X-Datum-Signature" => Webhooks::Secrets.signature(secret, body) }
    result = Webhooks::Request.new(url, allow_private: allow_private).post(body, headers)
    tries.create!(webhook_id: webhook_id, status: result.status, error: result.error&.truncate(250), duration_ms: result.duration_ms, created_at: now)
    result.ok? ? delivered(result) : failed(result)
  end

  # Again, now (an owner's "Send again"), whatever came of it before.
  def send_again!
    update!(state: "pending", next_attempt_at: nil)
    enqueue_after_commit
  end

  def secret = webhook ? webhook.signing_secret : Webhooks::Secrets.decrypt(secret_ciphertext)

  private
    def delivered(result)
      update!(state: "delivered", attempts: attempts_count, delivered_at: Time.current, last_status: result.status, last_error: nil, next_attempt_at: nil)
      webhook&.succeeded!
    end

    def failed(result)
      wait = RETRY_AFTER[attempts_count - 1] || RETRY_AFTER.last
      give_up = created_at + GIVE_UP_AFTER < Time.current + wait
      update!(state: give_up ? "failed" : "pending", attempts: attempts_count, last_status: result.status,
        last_error: result.error&.truncate(250), next_attempt_at: (Time.current + wait unless give_up))
      webhook&.failed!(result.error)
      DeliverWebhooksJob.set(wait: wait).perform_later([ id ]) unless give_up
    end

    # Not sent now (its webhook is off, or at its rate): back to waiting.
    def release
      if webhook&.switched_on?
        update!(state: "pending", next_attempt_at: 1.minute.from_now)
        DeliverWebhooksJob.set(wait: 1.minute).perform_later([ id ])
      else
        update!(state: "stopped", next_attempt_at: nil)
      end
    end

    def attempts_count = tries.count
end

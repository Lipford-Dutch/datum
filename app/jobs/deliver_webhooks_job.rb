# Sends webhook deliveries (M11), in three ways:
#   webhook_id: the one job that drains a webhook's due deliveries, oldest
#     first, at most Webhook::SENDS_PER_MINUTE a minute. It holds the
#     webhook's drain lease while it works (Webhook#drain_later queued it
#     holding it: leased), comes back after a minute when at the rate, gives
#     its thread back after SLICE so one slow receiver never holds a worker
#     for long, and once nothing is due lets the lease go and comes back
#     when the next retry is due.
#   ids: one-off deliveries (M12's rules), each on its own.
#   nothing: the minute's sweep. It takes back tries left "sending" by a
#     process that ended, starts the drain of every webhook with something
#     due, sends due one-off deliveries, and removes finished deliveries
#     older than KEEP_FOR.
# Each delivery is claimed and sent on its own, so one that fails, or
# raises, never stops the rest.
class DeliverWebhooksJob < ApplicationJob
  queue_as :default

  SWEEP = 500 # deliveries a sweep takes at most
  KEEP_FOR = 30.days # how long a finished delivery and its attempts stay listed
  SLICE = 30.seconds # a drain gives its thread back after this long

  def perform(ids = nil, webhook_id: nil, leased: false)
    if webhook_id then drain(Webhook.find_by(id: webhook_id), leased: leased)
    elsif ids then Delivery.where(id: ids, webhook_id: nil).find_each { send_one(it) }
    else sweep
    end
  end

  private
    def drain(webhook, leased:)
      return unless webhook
      return unless leased || take_lease(webhook)

      started = Time.current
      loop do
        return release(webhook) unless webhook.reload.switched_on?
        return come_back(webhook, wait: 1.minute) unless webhook.within_rate?
        return come_back(webhook) if Time.current - started > SLICE

        delivery = webhook.next_due
        break unless delivery

        webhook.update_columns(drain_queued_at: Time.current) # still at work
        send_one(delivery)
      end
      release(webhook)
      # A delivery queued just as the lease went: drain it now, unless another job took it.
      return drain(webhook, leased: true) if webhook.next_due && take_lease(webhook)

      later = webhook.deliveries.where(state: "pending").minimum(:next_attempt_at)
      self.class.set(wait_until: later).perform_later(webhook_id: webhook.id) if later
    end

    def take_lease(webhook)
      Webhook.where(id: webhook.id).where("drain_queued_at IS NULL OR drain_queued_at < ?", Webhook::DRAIN_LEASE.ago)
        .update_all(drain_queued_at: Time.current) == 1
    end

    def release(webhook) = Webhook.where(id: webhook.id).update_all(drain_queued_at: nil)

    # Again later, keeping the lease so no other drain starts meanwhile.
    def come_back(webhook, wait: nil)
      webhook.update_columns(drain_queued_at: Time.current)
      (wait ? self.class.set(wait: wait) : self.class).perform_later(webhook_id: webhook.id, leased: true)
    end

    def send_one(delivery)
      claim = delivery.claim
      delivery.attempt!(claim) if claim
    rescue StandardError => error
      Rails.logger.error("Webhook delivery #{delivery.id} could not be sent: #{error.class}: #{error.message}")
      Delivery.where(id: delivery.id, state: "sending", claim_token: claim).update_all(state: "pending", claim_token: nil, next_attempt_at: 1.minute.from_now, updated_at: Time.current)
    end

    def sweep
      Delivery.where(state: "sending").where(updated_at: ...Delivery::STUCK_AFTER.ago).update_all(state: "pending", claim_token: nil, updated_at: Time.current)
      Webhook.switched_on.where(id: Delivery.due.where.not(webhook_id: nil).select(:webhook_id)).find_each(&:drain_later)
      Delivery.due.where(webhook_id: nil).order(:id).limit(SWEEP).each { send_one(it) }
      old = Delivery.where.not(state: %w[pending sending]).where(created_at: ...KEEP_FOR.ago).limit(SWEEP).ids
      Delivery.where(id: old).delete_all if old.any? # their attempts go with them (on delete cascade)
    end
end

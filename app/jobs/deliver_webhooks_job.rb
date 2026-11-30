# Sends deliveries (M11): the ones named, after the write that queued them
# commits; or, with none named, every delivery that is due (the recurring
# sweep, which also takes back tries left "sending" by a process that
# ended, and removes finished deliveries older than KEEP_FOR). Each
# delivery is claimed and sent on its own, so one that fails, or raises,
# never stops the rest.
class DeliverWebhooksJob < ApplicationJob
  queue_as :default

  SWEEP = 500 # deliveries a sweep takes at most
  KEEP_FOR = 30.days # how long a finished delivery and its attempts stay listed

  def perform(ids = nil)
    if ids.nil?
      Delivery.where(state: "sending").where(updated_at: ...Delivery::STUCK_AFTER.ago).update_all(state: "pending", updated_at: Time.current)
      old = Delivery.where.not(state: %w[pending sending]).where(created_at: ...KEEP_FOR.ago).limit(SWEEP).ids
      Delivery.where(id: old).delete_all if old.any? # their attempts go with them (on delete cascade)
      ids = Delivery.due.order(:next_attempt_at, :id).limit(SWEEP).pluck(:id)
    end
    Delivery.where(id: ids).find_each do |delivery|
      delivery.attempt! if delivery.claim
    rescue StandardError => error
      Rails.logger.error("Webhook delivery #{delivery.id} could not be sent: #{error.class}: #{error.message}")
      Delivery.where(id: delivery.id, state: "sending").update_all(state: "pending", next_attempt_at: 1.minute.from_now, updated_at: Time.current)
    end
  end
end

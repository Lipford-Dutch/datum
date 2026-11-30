# Removes Idempotency-Key answers older than a day (M11), in batches, so
# they never pile up for agents that stop sending keys.
class RemoveOldIdempotencyKeysJob < ApplicationJob
  queue_as :default

  BATCH = 1_000

  def perform
    loop do
      ids = IdempotencyKey.expired.limit(BATCH).ids
      break if ids.empty?

      IdempotencyKey.where(id: ids).delete_all
    end
  end
end

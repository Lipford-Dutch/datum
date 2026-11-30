# One try at sending a Delivery (M11): the status it got or the error, and
# how long it took. webhook_id is kept for the per-webhook rate limit.
class DeliveryAttempt < ApplicationRecord
  belongs_to :delivery

  def ok? = error.nil? && status.to_i.between?(200, 299)
end

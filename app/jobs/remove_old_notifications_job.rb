# Removes notifications older than 90 days (Notification::KEEP_FOR), each on
# its own. Runs daily (config/recurring.yml).
class RemoveOldNotificationsJob < ApplicationJob
  queue_as :default

  def perform
    failed = Notification.remove_expired
    Rails.logger.warn("RemoveOldNotificationsJob: #{failed} notifications could not be removed; see the errors above") if failed.positive?
  end
end

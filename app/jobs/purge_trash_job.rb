# Deletes for good, with their files, the pages trashed more than 30 days ago.
# Runs daily (config/recurring.yml).
class PurgeTrashJob < ApplicationJob
  queue_as :default

  def perform
    failed = Page.purge_expired
    Rails.logger.warn("PurgeTrashJob: #{failed} trashed pages could not be deleted; see the errors above") if failed.positive?
  end
end

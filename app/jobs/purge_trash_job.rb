# Deletes for good, with their files, the pages trashed more than 30 days ago.
# Runs daily (config/recurring.yml).
class PurgeTrashJob < ApplicationJob
  queue_as :default

  def perform
    Page.purge_expired
  end
end

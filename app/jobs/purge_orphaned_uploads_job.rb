# Deletes files nothing holds: uploaded but never saved into a page, a row
# or a comment. One from the last day stays, since the editor it was
# dropped into may still be open. Runs daily (config/recurring.yml).
class PurgeOrphanedUploadsJob < ApplicationJob
  queue_as :default

  KEEP_FOR = 24.hours

  # purge asks the database once more: a file saved into something meanwhile
  # is kept (its attachment's foreign key refuses the delete).
  def perform
    ActiveStorage::Blob.unattached.where(created_at: ..KEEP_FOR.ago).find_each do |blob|
      blob.purge
    rescue StandardError => error
      Rails.logger.error("Could not delete the orphaned file #{blob.id}: #{error.class}: #{error.message}")
    end
  end
end

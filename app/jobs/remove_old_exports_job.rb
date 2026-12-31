# Removes workspace exports' files once they can no longer be downloaded,
# ends exports whose process stopped, and removes zips left half written
# (WorkspaceExport.remove_old). Hourly (config/recurring.yml), and when a server
# has started (config/puma.rb).
class RemoveOldExportsJob < ApplicationJob
  queue_as :default

  def perform
    WorkspaceExport.remove_old
  end
end

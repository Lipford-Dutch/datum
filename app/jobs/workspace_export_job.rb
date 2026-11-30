# Makes a workspace export's zip (WorkspaceExport#build), which says itself
# when it fails.
class WorkspaceExportJob < ApplicationJob
  queue_as :default

  def perform(export)
    export.build
  end
end

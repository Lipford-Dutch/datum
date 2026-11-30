# Reads an import's file in the background (Import#read!), which says
# itself when the file is refused. A read lost with its process is started
# again when the import is looked at (Import#read_again_if_lost).
class ImportReadJob < ApplicationJob
  queue_as :default

  def perform(import)
    import.read!
  end
end

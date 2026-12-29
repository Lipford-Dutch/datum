# Removes sessions left unused past Session::IDLE_LIMIT, which can no longer
# resume. Runs daily (config/recurring.yml).
class RemoveOldSessionsJob < ApplicationJob
  queue_as :default

  def perform
    Session.expired.in_batches.delete_all
  end
end

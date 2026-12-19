# Runs a BulkTask. A failure is retried, each attempt carrying on from where
# the task got to; after the last attempt, or at once when the member may no
# longer do it, the task stops and says how far it got.
class BulkTaskJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 5 do |job, _error|
    job.arguments.first.stop
  end

  def perform(task)
    task.run
  rescue Import::Refused
    task.stop(:refused)
  rescue Access::Denied
    task.stop(:denied)
  end
end

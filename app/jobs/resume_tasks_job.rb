# Starts again every BulkTask whose process ended (a deploy, a crash, a
# restart), whatever started it and whether or not a grid is watching: a
# recalculation a row write handed to the background must finish even if
# nobody asks.
#
# Once when the app boots (config/initializers/resume_tasks.rb): where jobs
# run inside the app's own process (development's in-process queue), every
# task left queued or running lost its worker with that process, so all of
# them go again; where a separate queue runs them (Solid Queue), only those
# with no progress for BulkTask::STALE. And every minute where Solid Queue's
# recurring tasks run (config/recurring.yml). Each task on its own, so one
# that fails to start does not stop the rest.
class ResumeTasksJob < ApplicationJob
  queue_as :default

  # all: every unfinished task, not only stale ones.
  def perform(all: false)
    tasks = BulkTask.where(state: %w[queued running])
    tasks = tasks.where(updated_at: ...BulkTask::STALE.ago) unless all
    tasks.find_each do |task|
      task.enqueue
    rescue StandardError => error
      Rails.logger.error("Could not start task #{task.id} again: #{error.class}: #{error.message}")
    end
  end

  # Whether jobs run inside this process, and so die with it.
  def self.in_process? = queue_adapter_name.to_s.in?(%w[async inline])
end

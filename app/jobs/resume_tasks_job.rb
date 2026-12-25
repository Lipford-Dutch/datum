# Starts again every BulkTask whose process ended (a deploy, a crash, a
# restart), whatever started it and whether or not a grid is watching: a
# recalculation a row write handed to the background must finish even if
# nobody asks.
#
# Once when a server has booted (at_boot, from config/puma.rb): one server
# owns a data folder, so every lease it finds was held by a server that is
# gone, and every task left queued or running goes again at once (#134). And
# every minute where Solid Queue's recurring tasks run (config/recurring.yml),
# those with no progress for BulkTask::STALE and no job at work on them. Each
# task on its own, so one that fails to start does not stop the rest.
class ResumeTasksJob < ApplicationJob
  queue_as :default

  # When a server has started: every lease let go now, before any job of
  # the new server can take one, and every unfinished task queued again.
  def self.at_boot
    BulkTask.release_leases
    perform_later(all: true, release: false)
  end

  # all: every unfinished task, not only stale ones. release: let every
  # lease go first (at_boot has).
  def perform(all: false, release: all)
    BulkTask.release_leases if release
    tasks = all ? BulkTask.unfinished : BulkTask.lost
    tasks.find_each do |task|
      all ? task.enqueue : task.picked_up
    rescue StandardError => error
      Rails.logger.error("Could not start task #{task.id} again: #{error.class}: #{error.message}")
    end
  end
end

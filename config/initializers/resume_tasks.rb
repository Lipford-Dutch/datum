# When the app server boots, background tasks a previous process left
# unfinished are started again (ResumeTasksJob): all of them when jobs run
# in this process (they died with the last one), the stale ones otherwise.
Rails.application.config.after_initialize do
  ResumeTasksJob.perform_later(all: ResumeTasksJob.in_process?) if defined?(Rails::Server)
rescue StandardError => error
  Rails.logger.warn("Could not queue ResumeTasksJob at boot: #{error.class}: #{error.message}")
end

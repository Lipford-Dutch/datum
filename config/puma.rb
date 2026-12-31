# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1. You can set it to `auto` to automatically start a worker
# for each available processor.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT", 3000)

# Allow puma to be restarted by `bin/rails restart` command. It writes
# tmp/restart.txt in the app's folder as it starts, which in the desktop app is
# inside the signed Datum.app: macOS then finds the app changed.
plugin :tmp_restart unless ENV["DATUM_DESKTOP"]

# Run the Solid Queue supervisor inside of Puma for single-server deployments:
# a forked process, or threads in the server where Ruby cannot fork (Windows).
if ENV["SOLID_QUEUE_IN_PUMA"]
  require_relative "../lib/datum/queue_mode"
  plugin :solid_queue
  solid_queue_mode Datum.solid_queue_mode
end

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

# The server starts here in every way it is run: say what an earlier restore left.
require_relative "../lib/datum/data_path"
require_relative "../lib/datum/restore/swap"
left = Datum::Restore::Swap.leftovers(Datum.data_path)
warn "datum: #{left}." if left

# #134: once this server has started, background tasks a stopped server left
# unfinished go on at once (ResumeTasksJob.at_boot): one server owns a data
# folder, so any lease it finds was held by a server that is gone. Here and
# not in an initializer, because every way datum serves requests boots Puma
# with this file (bin/rails server, which bin/dev and the Docker image run,
# and the desktop app's own `puma -C config/puma.rb`), and nothing else does
# (a console, bin/rails runner, rake, and the tests' server, which Capybara
# starts without Puma's launcher, never fire after_booted). In cluster mode
# without preloading the app is not loaded here, and the every-minute
# ResumeTasksJob (config/recurring.yml) picks the tasks up instead.
after_booted do
  if defined?(Rails) && Rails.application&.initialized?
    Rails.application.executor.wrap do
      ResumeTasksJob.at_boot
      RemoveOldExportsJob.perform_later # an hourly job, and a desktop app may not be open that long
    end
  end
rescue StandardError => error
  warn "datum: could not start unfinished tasks again at boot: #{error.class}: #{error.message}"
end

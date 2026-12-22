# How Solid Queue runs inside Puma (config/puma.rb, SOLID_QUEUE_IN_PUMA, which
# the desktop app always sets). Its plugin forks the supervisor by default,
# and a Ruby that cannot fork (Ruby on Windows) raises as soon as Puma has
# booted, so the server stops. There it runs the supervisor, dispatcher,
# workers and scheduler as threads inside the server instead.
module Datum
  # :fork where this Ruby can fork, :async where it cannot.
  def self.solid_queue_mode(can_fork: Process.respond_to?(:fork))
    can_fork ? :fork : :async
  end
end

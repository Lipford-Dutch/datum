require "active_support"
require "active_support/time"

# The workspace's time zone: what "today" means for TODAY() and NOW(), and
# when the time-reading formulas are worked out again. M15 made it a
# workspace setting (Workspace#time_zone, owners only); DATUM_TIME_ZONE (a
# zone name such as "America/New_York") is only the zone a new workspace
# starts with, UTC when it is unset.
module Datum
  class << self
    # DATUM_TIME_ZONE, or UTC. Raises for a name that is not a time zone.
    def default_time_zone
      name = ENV["DATUM_TIME_ZONE"].to_s.strip
      return ActiveSupport::TimeZone["UTC"] if name.empty?

      ActiveSupport::TimeZone[name] || raise(ArgumentError, "DATUM_TIME_ZONE is #{name.inspect}, which is not a time zone. Use a name like America/New_York.")
    end

    # The workspace's zone once the app is loaded; the default before.
    def time_zone
      (::Workspace.time_zone if defined?(::Workspace) && defined?(::Rails) && Rails.application&.initialized?) || default_time_zone
    end

    # The time now, in the workspace's zone.
    def now = Time.current.in_time_zone(time_zone)
  end
end

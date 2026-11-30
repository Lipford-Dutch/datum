require "active_support"
require "active_support/time"

# The workspace's time zone: what "today" means for TODAY() and NOW(), and
# when the daily recalculation runs. Read from DATUM_TIME_ZONE (a zone name
# such as "America/New_York" or "Eastern Time (US & Canada)"); UTC when it
# is unset. One place, so it can become a workspace setting later (M7 adds
# a Workspace record).
module Datum
  class << self
    def time_zone
      name = ENV["DATUM_TIME_ZONE"].to_s.strip
      return ActiveSupport::TimeZone["UTC"] if name.empty?

      ActiveSupport::TimeZone[name] || raise(ArgumentError, "DATUM_TIME_ZONE is #{name.inspect}, which is not a time zone. Use a name like America/New_York.")
    end

    # The time now, in the workspace's zone.
    def now = Time.current.in_time_zone(time_zone)
  end
end

# The workspace's clock: every time a member reads or writes is on it, in
# the workspace's time zone (Workspace#time_zone, which an owner sets).
# Times are stored in UTC; nothing else turns one into text or back.
module Clock
  module_function

  # The zone, read once a request or job (Workspace forgets it on a change).
  def zone = Current.time_zone ||= Datum.time_zone

  # A stored time, or its ISO 8601 text, on the workspace's clock.
  def local(time) = (time.is_a?(String) ? Time.iso8601(time) : time).in_time_zone(zone)

  def today = Time.current.in_time_zone(zone).to_date

  def day(time) = local(time).strftime("%Y-%m-%d")

  # "2026-11-29 14:02"; seconds are for logs, where order matters.
  def stamp(time, seconds: false) = local(time).strftime(seconds ? "%Y-%m-%d %H:%M:%S" : "%Y-%m-%d %H:%M")
end

# Times as members read them, on the workspace's clock (Clock).
module ClockHelper
  # <time>2026-11-29 14:02</time>, its exact instant in the attribute.
  def time_stamp(time, seconds: false, **attributes)
    tag.time(Clock.stamp(time, seconds: seconds), datetime: time.utc.iso8601, **attributes)
  end
end

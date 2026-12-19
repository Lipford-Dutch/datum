# A date, stored as YYYY-MM-DD text; with the time included, as ISO 8601 in
# UTC to the second (2026-11-29T14:02:05Z). Both sort and compare as text.
#
# Parsing is strict: the date must exist and the time be in range (00:00 to
# 23:59:59) before anything is built, so nothing rolls forward. A date-only
# field takes the date as written and ignores any time and offset; a time
# with no offset is one on the workspace's clock (Clock). The stored year is
# 1 to 9999.
#
# "within" (#77) keeps the dates in a span counted from today, named by a
# Field::RelativeDate preset (today, this_week, overdue...), worked out on
# the workspace's clock each time the filter is read.
class Field::Types::Date < Field::Type
  WRITTEN = /\A(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(?:(Z)|([+-])(\d{2}):?(\d{2}))?)?\z/i

  STORED_TIME = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/

  def self.operators = %w[= != < <= > >= within is_empty is_not_empty]

  def self.option_specs
    [ { name: "include_time", label: "Include a time", kind: :boolean, default: false } ]
  end

  def cast(raw, row: nil)
    raw = raw.iso8601 if raw.respond_to?(:iso8601)
    return nil if raw.nil? || (raw.is_a?(String) && raw.strip.empty?)
    refuse unless raw.is_a?(String)

    parts = raw.strip.match(WRITTEN) || refuse
    date = written_date(parts)
    return in_range(date).iso8601 unless include_time?

    in_range(utc_time(date, parts)).utc.iso8601
  end

  def format(value)
    return "" if value.nil?

    include_time? ? Clock.stamp(value, seconds: true).delete_suffix(":00") : value
  end

  def text(value) = value.to_s

  # A stored time becoming a day is the day it falls on at the workspace.
  def convert(value, from:)
    return super if value.nil? || include_time?

    text = from.text(value).to_s
    super(text.match?(STORED_TIME) ? Clock.day(text) : value, from: text.match?(STORED_TIME) ? self : from)
  end

  # What a date or datetime-local input shows, to the second.
  def input(value)
    return "" if value.nil?

    include_time? ? Clock.local(value).strftime("%Y-%m-%dT%H:%M:%S") : value
  end

  def filter_sql(op, raw)
    return super unless op == "within"

    # A day as stored: its text, or the instant it starts at the workspace.
    Field::RelativeDate.filter_sql(sql, raw, field) do |day|
      include_time? ? Clock.zone.local(day.year, day.month, day.day).utc.iso8601 : day.iso8601
    end
  end

  private
    def include_time? = options["include_time"] == true

    def written_date(parts)
      year, month, day = parts[1..3].map(&:to_i)
      refuse unless ::Date.valid_date?(year, month, day)

      ::Date.new(year, month, day)
    end

    def utc_time(date, parts)
      hour, minute, second = parts[4].to_i, parts[5].to_i, parts[6].to_i
      refuse unless hour < 24 && minute < 60 && second < 60

      return Clock.zone.local(date.year, date.month, date.day, hour, minute, second) unless parts[7] || parts[8]

      offset = 0
      if parts[8]
        offset_hours, offset_minutes = parts[9].to_i, parts[10].to_i
        refuse unless offset_hours <= 14 && offset_minutes < 60
        offset = (offset_hours * 3600 + offset_minutes * 60) * (parts[8] == "-" ? -1 : 1)
      end
      Time.utc(date.year, date.month, date.day, hour, minute, second) - offset
    end

    # The year as stored (in UTC for a time) must be 1 to 9999.
    def in_range(value)
      refuse unless (1..9999).cover?(value.year)
      value
    end

    def refuse
      invalid(include_time? ? "must be a date and time, like 2026-11-29 14:02" : "must be a date, like 2026-11-29")
    end
end

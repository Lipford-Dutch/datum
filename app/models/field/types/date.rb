# A date, stored as YYYY-MM-DD text; with the time included, as ISO 8601 in
# UTC (2026-11-29T14:02:00Z). Both sort and compare as text.
class Field::Types::Date < Field::Type
  DATE = /\A\d{4}-\d{2}-\d{2}\z/
  DATE_TIME = /\A\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?\z/i

  def self.operators = %w[= != < <= > >= is_empty is_not_empty]

  def self.option_specs
    [ { name: "include_time", label: "Include a time (UTC)", kind: :boolean, default: false } ]
  end

  def cast(raw, row: nil)
    raw = raw.iso8601 if raw.respond_to?(:iso8601)
    return nil if raw.nil? || (raw.is_a?(String) && raw.strip.empty?)
    refuse unless raw.is_a?(String)

    include_time? ? cast_time(raw.strip) : cast_date(raw.strip)
  end

  def format(value)
    return "" if value.nil?

    include_time? ? Time.iso8601(value).utc.strftime("%Y-%m-%d %H:%M") : value
  end

  def text(value) = value.to_s

  def input(value)
    return "" if value.nil?

    include_time? ? Time.iso8601(value).utc.strftime("%Y-%m-%dT%H:%M") : value
  end

  private
    def include_time? = options["include_time"] == true

    def cast_date(text)
      date =
        if text.match?(DATE) then ::Date.iso8601(text)
        elsif text.match?(DATE_TIME) then utc.parse(text).to_date
        else refuse
        end
      in_range(date).iso8601
    rescue ArgumentError, Date::Error
      refuse
    end

    def cast_time(text)
      refuse unless text.match?(DATE) || text.match?(DATE_TIME)

      time = utc.parse(text)
      refuse if time.nil?
      in_range(time.to_date)
      time.utc.iso8601
    rescue ArgumentError
      refuse
    end

    # A time with no offset is read as UTC.
    def utc = ActiveSupport::TimeZone["UTC"]

    def in_range(date)
      refuse unless (1..9999).cover?(date.year)
      date
    end

    def refuse
      invalid(include_time? ? "must be a date and time, like 2026-11-29 14:02" : "must be a date, like 2026-11-29")
    end
end

# When the row was added: the row's own created_at, read on the
# workspace's clock. "within" (#77) takes a Field::RelativeDate preset.
class Field::Types::CreatedTime < Field::Type
  include Field::Types::System

  def self.operators = %w[< <= > >= within]

  def read(row) = row.created_at

  def format(value) = value.nil? ? "" : Clock.stamp(value)

  def json(value) = value&.utc&.iso8601

  def text(value) = json(value).to_s

  def sql = "pages.#{column}"

  def filter_sql(op, raw)
    return super unless op == "within"

    Field::RelativeDate.filter_sql(sql, raw, field) { |day| Clock.zone.local(day.year, day.month, day.day) }
  end

  private
    def column = "created_at"

    # A date means its start, on the workspace's clock.
    def operand(raw)
      text = raw.to_s.strip
      time = Clock.zone.parse(text) if text.match?(/\A\d{4}-\d{2}-\d{2}/)
      time || invalid("needs a date to compare with, like 2026-11-29")
    rescue ArgumentError
      invalid "needs a date to compare with, like 2026-11-29"
    end
end

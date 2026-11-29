# When the row was added: the row's own created_at, in UTC.
class Field::Types::CreatedTime < Field::Type
  include Field::Types::System

  def self.operators = %w[< <= > >=]

  def read(row) = row.created_at

  def format(value) = value.nil? ? "" : value.utc.strftime("%Y-%m-%d %H:%M")

  def json(value) = value&.utc&.iso8601

  def text(value) = json(value).to_s

  def sql = "pages.#{column}"

  private
    def column = "created_at"

    # A date means its start, in UTC.
    def operand(raw)
      text = raw.to_s.strip
      time = ActiveSupport::TimeZone["UTC"].parse(text) if text.match?(/\A\d{4}-\d{2}-\d{2}/)
      time || invalid("needs a date to compare with, like 2026-11-29")
    rescue ArgumentError
      invalid "needs a date to compare with, like 2026-11-29"
    end
end

# What lookups, rollups and formulas share: datum works their values out
# (Rows::Write::Recalc keeps them in vals as a cache, refreshed in the write
# that changes what they read), so a submitted value is refused, a retype
# neither starts nor ends at one, and a stored error reads as one.
#
# An error is stored as { "error" => sentence, "kind" => kind, "root" =>
# the first error's sentence }, from Formula::Error.
#
# A computed value of one kind (a number, text, a date, true or false) is
# drawn, filtered and sorted like a field of that kind: shown_as is a stand-in
# field of that type (never saved) with this field's key.
module Field::Types::Computed
  extend ActiveSupport::Concern

  # The plain types a computed value can be shown as, by engine value type.
  SHOWN_AS = { number: "number", text: "text", boolean: "checkbox", date: "date", datetime: "date" }.freeze

  class_methods do
    def system? = true
  end

  def cast(_raw, row: nil) = invalid("is worked out by datum and cannot be changed")

  def convert(_value, from:) = nil

  def self.error?(value) = value.is_a?(Hash) && value.key?("error")

  def error?(value) = Field::Types::Computed.error?(value)

  # The sentence an error holds, for the row page and a cell's tooltip.
  def error_message(value) = (value["error"] if error?(value))

  # The engine's value type of this field's values (Computed::Values).
  def value_kind = :any

  # An error matches only "is an error" and "is not empty"; it never
  # matches a comparison, and sorts last either way, after blanks.
  def operators = (shown_as&.operators || %w[is_empty is_not_empty]) + %w[is_error]

  def sortable? = shown_as ? shown_as.sortable? : false

  # The value in SQL with an error read as blank, so "is it blank" puts
  # errors with the blanks (last), and sort_sql then puts them after them.
  def sql = "(CASE WHEN #{error_sql} THEN NULL ELSE #{stored_sql} END)"

  def sort_sql = "CASE WHEN #{error_sql} THEN 1 ELSE 0 END, #{shown_as ? shown_as.sort_sql : stored_sql}"

  # Blanks are one group and errors another, after them: every error groups
  # as one blob, which no stored value (text, number) can equal.
  def group_sql = "(CASE WHEN #{error_sql} THEN X'00' ELSE #{stored_sql} END)"

  def filter_sql(op, raw)
    case op
    when "is_error" then [ error_sql ]
    when "is_empty" then [ "#{stored_sql} IS NULL" ]
    when "is_not_empty" then [ "#{stored_sql} IS NOT NULL" ]
    else
      fragment, *binds = value_filter_sql(op, raw)
      [ "(#{fragment}) AND NOT #{error_sql}", *binds ]
    end
  end

  def format(value)
    return "Error" if error?(value)
    return Array(value).map { shown_as ? shown_as.format(it) : it.to_s }.join(", ") if value.is_a?(Array)

    shown_as ? shown_as.format(value) : super
  end

  def text(value)
    return "Error" if error?(value)

    shown_as && !value.is_a?(Array) ? shown_as.text(value) : format(value)
  end

  # A stand-in of the plain type this field's values are shown as, or nil
  # for a list or a value of no one kind.
  def shown_as
    type = SHOWN_AS[value_kind]
    return unless type

    options = shown_options.merge(value_kind == :datetime ? { "include_time" => true } : {})
    @shown_as = nil unless @shown_as&.field&.type == type && @shown_as.field.options == options
    @shown_as ||= Field.new(key: key, name: field.name, type: type == "number" ? number_type : type, options: options).value_type
  end

  private
    # A comparison on the value itself, by the kind it is shown as.
    def value_filter_sql(op, raw)
      raise ArgumentError, "#{op} is not an operator of #{label}" unless shown_as

      shown_as.filter_sql(op, raw)
    end

    def stored_sql = Field::Type.instance_method(:sql).bind_call(self)

    # Whether the stored value is an error ({ "error" => ... }); never NULL.
    def error_sql = "coalesce(json_type(pages.vals, '$.\"#{key}\"') = 'object', 0)"

    # Number formatting: plain, currency or percent, and decimal places.
    def number_type = options["format"].in?(%w[currency percent]) ? options["format"] : "number"

    def shown_options
      { "decimals" => options["decimals"], "symbol" => options["symbol"].presence || "$" }.compact
    end
end

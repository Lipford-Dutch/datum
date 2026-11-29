# Ticked or not. A tick is stored as true; an empty box stores nothing.
class Field::Types::Checkbox < Field::Type
  TICKED = %w[true 1 yes y on checked ticked x].freeze
  EMPTY = [ "", "false", "0", "no", "n", "off", "unchecked" ].freeze

  def self.operators = %w[is]

  def cast(raw, row: nil)
    case raw
    when true then true
    when false, nil then nil
    when 1 then true
    when 0 then nil
    when String
      word = raw.strip.downcase
      return true if TICKED.include?(word)
      return nil if EMPTY.include?(word)

      invalid "must be ticked or not (true or false)"
    else invalid "must be ticked or not (true or false)"
    end
  end

  def format(value) = value ? "Yes" : "No"

  def text(value) = value ? "Yes" : ""

  def json(value) = value == true

  # What the row form's box sends.
  def input(value) = value ? "true" : "false"

  def filter_sql(op, raw)
    raise ArgumentError, "#{op} is not an operator of #{label}" unless op == "is"

    cast(raw) ? [ "#{sql} = 1" ] : [ "#{sql} IS NULL" ]
  end
end

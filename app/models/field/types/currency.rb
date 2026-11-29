# An amount of money: a number with a symbol, two decimal places unless set.
# The symbol may be written once, at the start (after any sign) or the end.
class Field::Types::Currency < Field::Types::Number
  # Characters a symbol may not hold, since a number is made of them.
  NOT_IN_SYMBOL = /[0-9.,+\-e]/i

  def self.option_specs
    [ { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: 2 },
      { name: "symbol", label: "Symbol", kind: :text, maximum: 5, default: "$" } ]
  end

  def clean_options(raw, current: {})
    super.tap do |options|
      if options["symbol"].to_s.match?(NOT_IN_SYMBOL)
        raise Field::Type::Invalid, "A currency symbol cannot hold digits, a point, a comma, +, - or e."
      end
    end
  end

  def format(value)
    return "" if value.nil?

    digits = super
    digits.start_with?("-") ? "-#{symbol}#{digits.delete_prefix("-")}" : "#{symbol}#{digits}"
  end

  private
    def symbol = options["symbol"].to_s

    def example = "1234.50, 1,234.50 or #{symbol.presence || "$"}1,234.50"

    def unwrap(text)
      return text if symbol.empty?

      if text.start_with?(symbol) then text.delete_prefix(symbol).lstrip
      elsif text.match?(/\A[-+]/) && text[1..].lstrip.start_with?(symbol) then text[0] + text[1..].lstrip.delete_prefix(symbol).lstrip
      elsif text.end_with?(symbol) then text.delete_suffix(symbol).rstrip
      else text
      end
    end
end

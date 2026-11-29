# An amount of money: a number with a symbol, two decimal places unless set.
class Field::Types::Currency < Field::Types::Number
  def self.option_specs
    [ { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: 2 },
      { name: "symbol", label: "Symbol", kind: :text, maximum: 5, default: "$" } ]
  end

  def format(value)
    return "" if value.nil?

    digits = super
    digits.start_with?("-") ? "-#{symbol}#{digits.delete_prefix("-")}" : "#{symbol}#{digits}"
  end

  private
    def symbol = options["symbol"].to_s

    def strip(text)
      text = text.delete(symbol) if symbol.present?
      super
    end
end

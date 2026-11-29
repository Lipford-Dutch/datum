# A number, exact: read through BigDecimal, rounded to the decimal places
# when they are set, and stored as a JSON number. At most 15 significant
# digits, so the stored number reads back exactly.
class Field::Types::Number < Field::Type
  DIGITS = 15

  def self.operators = %w[= != < <= > >= is_empty is_not_empty]

  def self.option_specs
    [ { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: nil } ]
  end

  def cast(raw, row: nil)
    number = parse(raw)
    return nil if number.nil?

    number = number.round(decimals, BigDecimal::ROUND_HALF_UP) if decimals
    invalid "is too large" if number.abs >= BigDecimal(10)**DIGITS
    invalid "has more than #{DIGITS} digits" if number.nonzero? && number.n_significant_digits > DIGITS
    stored(number)
  end

  def format(value)
    return "" if value.nil?

    ActiveSupport::NumberHelper.number_to_delimited(plain(value))
  end

  def text(value) = value.nil? ? "" : plain(value)

  private
    def decimals = options["decimals"]

    # The number as entered or rounded, in plain digits: 1234.5, or 1234.50 at two places.
    def plain(value)
      number = decimal(value)
      decimals ? number.round(decimals, BigDecimal::ROUND_HALF_UP).to_s("F").then { pad(it) } : number.to_s("F").delete_suffix(".0")
    end

    def pad(digits)
      return digits.delete_suffix(".0") if decimals.zero?

      whole, fraction = digits.split(".")
      "#{whole}.#{fraction.to_s.ljust(decimals, "0")}"
    end

    def decimal(value) = value.is_a?(Float) ? BigDecimal(value.to_s) : BigDecimal(value)

    # A whole number is stored as an integer, any other as a float, which
    # round-trips exactly at 15 significant digits.
    def stored(number) = number.frac.zero? ? number.to_i : number.to_f

    # What may surround the digits in text: spaces and thousands commas here;
    # a currency symbol or a percent sign in the subclasses.
    def strip(text) = text.delete(" ,_")

    def parse(raw)
      case raw
      when nil then nil
      when Integer then BigDecimal(raw)
      when Float, BigDecimal then raw.finite? ? decimal(raw) : not_a_number
      when String
        text = strip(raw.strip)
        return nil if text.empty?

        text.match?(/\A[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d{1,3})?\z/i) ? BigDecimal(text) : not_a_number
      else not_a_number
      end
    end

    def not_a_number = invalid("is not a number")

    # A filter compares with the number as given, not rounded.
    def operand(raw)
      number = parse(raw)
      invalid "needs a number to compare with" if number.nil?
      stored(number)
    end
end

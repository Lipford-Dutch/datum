# A number, exact: read through BigDecimal, rounded to the decimal places
# when they are set, and stored as a JSON number. At most 15 significant
# digits and below 10^15, so the stored number reads back exactly.
#
# Text is digits with an optional sign, decimal point and exponent; commas
# only as thousands separators (1,234,567.89). Anything else is refused with
# a sentence that says what is accepted, never guessed at.
class Field::Types::Number < Field::Type
  DIGITS = 15
  NUMBER = /\A[-+]?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d*)?|\.\d+)(?:e[-+]?\d{1,6})?\z/i

  def self.operators = %w[= != < <= > >= is_empty is_not_empty]

  def self.option_specs
    [ { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: nil } ]
  end

  def cast(raw, row: nil)
    number = parse(raw)
    return nil if number.nil?

    number = number.round(decimals, BigDecimal::ROUND_HALF_UP) if decimals
    if number.abs >= BigDecimal(10)**DIGITS
      invalid(number.negative? ? "is too small" : "is too large")
    end
    invalid "has more than #{DIGITS} digits" if number.nonzero? && number.n_significant_digits > DIGITS
    stored(number).tap { invalid "is too small to store" unless decimal(it) == number }
  end

  def format(value)
    return "" if value.nil?

    ActiveSupport::NumberHelper.number_to_delimited(plain(value))
  end

  def text(value) = value.nil? ? "" : plain(value)

  private
    def decimals = options["decimals"]

    # How the number may be written, for the refusal.
    def example = "1234.5 or 1,234.5"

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

    # The text around the digits a subclass allows (a symbol, a percent sign), taken off once.
    def unwrap(text) = text

    def parse(raw)
      case raw
      when nil then nil
      when Integer then BigDecimal(raw)
      when Float then raw.finite? ? BigDecimal(raw, DIGITS) : not_a_number # JSON floats carry binary noise: 0.1 + 0.2
      when BigDecimal then raw.finite? ? raw : not_a_number
      when String
        text = unwrap(raw.strip)
        return nil if text.empty?

        text.match?(NUMBER) ? BigDecimal(text.delete(",").sub(/\.(?=e|\z)/i, "")) : not_a_number
      else not_a_number
      end
    end

    def not_a_number = invalid("is not a number: write it like #{example}")

    # A filter compares with the number as given, not rounded.
    def operand(raw)
      number = parse(raw)
      invalid "needs a number to compare with" if number.nil?
      stored(number)
    end
end

# The field type an import guesses for a column, from every value in it.
# Conservative: a type is guessed only when every value that is not blank
# fits it, so a column of ZIP codes or phone numbers with a leading zero
# stays text, as does any column with one value that does not fit.
#
# A date is guessed only when every value parses the same way: all as
# 2026-03-04, or all as day and month with a four-digit year. When they all
# read either way (03/04/2026), the guess is a date with no format, and the
# preview asks which it is (Import#problems refuses to start until then).
class Import::Guess
  NUMBER = /\A[-+]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?\z/
  LEADING_ZERO = /\A[-+]?0\d/
  CURRENCY = /\A(?<sign>[-+]?)\s?(?<symbol>[$€£¥])\s?(?<number>[\d,.]+)\z|\A(?<number2>[-+]?[\d,.]+)\s?(?<symbol2>[$€£¥])\z/
  PERCENT = /\A(?<number>[-+]?[\d,.]+)\s?%\z/
  CHECKBOX = %w[true false yes no].freeze
  URL = %r{\A(?:https?://|www\.)[^\s]+\.[^\s]+\z}i
  # A date as written in ISO order, with an optional time.
  ISO_DATE = /\A(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?\z/
  # Day and month in either order, then a four-digit year.
  DAY_MONTH = %r{\A(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})\z}
  DATE_FORMATS = %w[ymd mdy dmy].freeze
  # A select is guessed for a column with at most this many different
  # values, each appearing twice on average.
  SELECT_MAXIMUM = 12
  SELECT_MINIMUM_VALUES = 4

  # { "type", "options", "date_format" } for a column's values.
  def self.call(values) = new(values).call

  def initialize(values)
    @values = values.map(&:strip).reject(&:empty?)
  end

  def call
    return guess("text") if @values.empty?

    if @values.all? { CHECKBOX.include?(it.downcase) } then guess("checkbox")
    elsif @values.all? { number?(it) } then guess("number")
    elsif (symbol = currency_symbol) then guess("currency", { "symbol" => symbol, "decimals" => 2 })
    elsif @values.all? { (match = it.match(PERCENT)) && number?(match[:number]) } then guess("percent")
    elsif (dates = date_formats) then date_guess(dates)
    elsif @values.all? { it.match?(Field::Types::Email::FORMAT) && it.length <= Field::Types::Email::MAXIMUM } then guess("email")
    elsif @values.all? { it.match?(URL) && it.length <= Field::Types::Url::MAXIMUM } then guess("url")
    elsif @values.any? { it.include?("\n") || it.length > Field::Types::Text::MAXIMUM } then guess("long_text")
    elsif select? then guess("single_select")
    else guess("text")
    end
  end

  # The formats every value parses in ("ymd", "mdy", "dmy"), or nil when
  # they do not all parse one way.
  def date_formats
    formats = @values.reduce(DATE_FORMATS) { |left, value| left & formats_of(value) }
    formats.presence
  end

  # value as a stored date (YYYY-MM-DD, or ISO 8601 in UTC with a time) when
  # it reads as one in order ("ymd", "mdy" or "dmy"); otherwise nil.
  def self.date(value, order)
    parts = value.strip.match(order == "ymd" ? ISO_DATE : DAY_MONTH) or return
    year, month, day =
      case order
      when "ymd" then parts[1..3].map(&:to_i)
      when "mdy" then [ parts[3], parts[1], parts[2] ].map(&:to_i)
      else [ parts[3], parts[2], parts[1] ].map(&:to_i)
      end
    return unless ::Date.valid_date?(year, month, day) && year >= 1

    date = format("%04d-%02d-%02d", year, month, day)
    return date unless order == "ymd" && parts[4]

    hour, minute, second = parts[4].to_i, parts[5].to_i, parts[6].to_i
    "#{date}T#{format("%02d:%02d:%02d", hour, minute, second)}Z" if hour < 24 && minute < 60 && second < 60
  end

  private
    def guess(type, options = {}, date_format: nil)
      { "type" => type, "options" => options, "date_format" => date_format }
    end

    def date_guess(formats)
      timed = formats == [ "ymd" ] && @values.any? { it.match(ISO_DATE)&.[](4) }
      options = timed ? { "include_time" => true } : {}
      guess("date", options, date_format: formats.one? ? formats.first : nil)
    end

    # Digits with an optional sign, decimal point and thousands commas, at
    # most 15 significant digits, and no leading zero (a code, not a number).
    def number?(text)
      text.match?(NUMBER) && !text.match?(LEADING_ZERO) && text.delete("^0-9").sub(/\A0+/, "").length <= Field::Types::Number::DIGITS
    end

    # The one symbol every value is written with, or nil.
    def currency_symbol
      symbols = @values.map do |value|
        match = value.match(CURRENCY) or return nil
        number = match[:number] || match[:number2].to_s.delete_prefix("-").delete_prefix("+")
        return nil unless number?(number)

        match[:symbol] || match[:symbol2]
      end
      symbols.uniq.one? ? symbols.first : nil
    end

    def formats_of(value)
      DATE_FORMATS.select { self.class.date(value, it) }
    end

    # Few different values, each one used more than once on average, none long.
    def select?
      distinct = @values.map(&:downcase).uniq
      @values.size >= SELECT_MINIMUM_VALUES && distinct.size <= SELECT_MAXIMUM && distinct.size * 2 <= @values.size &&
        distinct.all? { it.length <= Field::Types::Choices::NAME_MAXIMUM && !it.match?(Field::Types::Choices::ID_FORMAT) }
    end
end

# The field type an import guesses for a column (M13), worked out one value
# at a time, so a file is read once and its rows are never all in memory. A
# guess is plain data (to_h, from_h), so the preview keeps it and works the
# guess out again for another header row without reading the file.
#
# Conservative: a type is guessed only when every value that is not blank
# fits it, so a column of ZIP codes or phone numbers with a leading zero
# stays text, as does any column with one value that does not fit. A date is
# guessed only when every value parses the same way: all as 2026-03-04, or
# all as day and month with a four-digit year. When they all read either way
# (03/04/2026), the guess is a date with no format, and the preview asks
# which it is (Import#problems refuses to start until then).
#
# Two things are kept beside the guess, for a column put into an existing
# field: the different values as written (names, as a select's choices are
# matched), and the order its dates are written in, read from the values
# that are dates at all (date_hint), so one value that is not a date does
# not make datum ask about dates that read only one way (B19, B28).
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
  # Different values kept as written: one more than a select may have choices.
  NAMES_KEPT = Field::Types::Choices::MAXIMUM + 1
  DAY_MONTH_FORMATS = %w[mdy dmy].freeze

  # { "type", "options", "date_format" } for a list of values.
  def self.call(values) = values.each_with_object(new) { |value, guess| guess.add(value) }.result

  def self.from_h(state) = new(state)

  def initialize(state = nil)
    @state = state ? state.deep_dup : {
      "count" => 0, "checkbox" => true, "number" => true, "percent" => true, "email" => true, "url" => true,
      "currency" => nil, "currency_ok" => true, "dates" => DATE_FORMATS.dup, "timed" => false, "long" => false,
      "distinct" => [], "select_ok" => true, "names" => [], "day_month" => DAY_MONTH_FORMATS.dup, "day_month_seen" => false
    }
  end

  def to_h = @state.deep_dup

  # Whether a cell's text needs a long text field.
  def self.long?(text) = text.strip.then { it.include?("\n") || it.length > Field::Types::Text::MAXIMUM }

  # long: that the value is the start of a text that is long.
  def add(raw, long: false)
    value = raw.to_s.strip
    return self if value.empty?

    s = @state
    s["count"] += 1
    s["checkbox"] &&= CHECKBOX.include?(value.downcase)
    s["number"] &&= number?(value)
    s["percent"] &&= (match = value.match(PERCENT)) && number?(match[:number]) || false
    s["email"] &&= value.match?(Field::Types::Email::FORMAT) && value.length <= Field::Types::Email::MAXIMUM
    s["url"] &&= value.match?(URL) && value.length <= Field::Types::Url::MAXIMUM
    s["long"] ||= long || self.class.long?(value)
    add_currency(value)
    if s["dates"].any?
      s["dates"] &= DATE_FORMATS.select { self.class.date(value, it) }
      s["timed"] ||= value.match(ISO_DATE)&.[](4).present?
    end
    add_distinct(value)
    add_name(value)
    add_day_month(value)
    self
  end

  # The different values, squished, as first written; at most NAMES_KEPT.
  def names = Array(@state["names"])

  # The order the dates are written in, when the values that are dates read
  # only one way: "ymd" when none is written day and month first; nil when
  # those read either way (03/04/2026), or when the guess was kept before
  # this was (an old preview).
  def date_hint
    return unless @state.key?("day_month")
    return "ymd" unless @state["day_month_seen"]

    @state["day_month"].one? ? @state["day_month"].first : nil
  end

  def result
    s = @state
    return guess("text") if s["count"].zero?

    if s["checkbox"] then guess("checkbox")
    elsif s["number"] then guess("number")
    elsif s["currency_ok"] && s["currency"] then guess("currency", { "symbol" => s["currency"], "decimals" => 2 })
    elsif s["percent"] then guess("percent")
    elsif s["dates"].any? then date_guess
    elsif s["email"] then guess("email")
    elsif s["url"] then guess("url")
    elsif s["long"] then guess("long_text")
    elsif select? then guess("single_select")
    else guess("text")
    end
  end

  # value as a stored date (YYYY-MM-DD, with a time as the file has it, which
  # is the workspace's) when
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
    "#{date}T#{format("%02d:%02d:%02d", hour, minute, second)}" if hour < 24 && minute < 60 && second < 60
  end

  private
    def guess(type, options = {}, date_format: nil)
      { "type" => type, "options" => options, "date_format" => date_format }
    end

    def date_guess
      formats = @state["dates"]
      timed = formats == [ "ymd" ] && @state["timed"]
      guess("date", timed ? { "include_time" => true } : {}, date_format: formats.one? ? formats.first : nil)
    end

    # Digits with an optional sign, decimal point and thousands commas, at
    # most 15 significant digits, and no leading zero (a code, not a number).
    def number?(text)
      text.match?(NUMBER) && !text.match?(LEADING_ZERO) && text.delete("^0-9").sub(/\A0+/, "").length <= Field::Types::Number::DIGITS
    end

    # The one symbol every value is written with.
    def add_currency(value)
      return unless @state["currency_ok"]

      match = value.match(CURRENCY)
      number = match && (match[:number] || match[:number2].to_s.delete_prefix("-").delete_prefix("+"))
      symbol = match && (match[:symbol] || match[:symbol2])
      ok = match && number?(number) && (@state["currency"].nil? || @state["currency"] == symbol)
      ok ? @state["currency"] = symbol : @state["currency_ok"] = false
    end

    # Up to one more than SELECT_MAXIMUM different values, as choices are
    # matched: squished, ignoring capitals.
    def add_distinct(value)
      return unless @state["select_ok"]

      name = value.squish
      if name.length > Field::Types::Choices::NAME_MAXIMUM || name.match?(Field::Types::Choices::ID_FORMAT)
        @state["select_ok"] = false
        return
      end
      key = name.downcase
      @state["distinct"] << key unless @state["distinct"].include?(key) || @state["distinct"].size > SELECT_MAXIMUM
    end

    def add_name(value)
      names = @state["names"] or return
      name = value.squish
      return if names.size >= NAMES_KEPT || name.length > Field::Types::Choices::NAME_MAXIMUM || names.any? { it.casecmp?(name) }

      names << name
    end

    # Narrows the day-and-month orders to those that read every such date.
    def add_day_month(value)
      return unless @state.key?("day_month") && value.match?(DAY_MONTH)

      fits = DAY_MONTH_FORMATS.select { self.class.date(value, it) }
      return if fits.empty? # not a date at all, such as 99/99/2026

      @state["day_month_seen"] = true
      @state["day_month"] &= fits
    end

    # Few different values, each one used more than once on average, none long.
    def select?
      distinct = @state["distinct"].size
      @state["select_ok"] && @state["count"] >= SELECT_MINIMUM_VALUES && distinct <= SELECT_MAXIMUM && distinct * 2 <= @state["count"]
    end
end

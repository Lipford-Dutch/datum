module Formula
  # The value rules: what each Ruby value is to a formula, how a field's stored
  # value is read, and how values become text. Blank is nil.
  module Values
    NAMES = {
      text: "text", number: "a number", boolean: "true or false", date: "a date",
      datetime: "a date and time", list: "a list", blank: "blank"
    }.freeze

    TOO_LONG = "The result is too long: a formula's text can be at most " \
      "#{MAX_TEXT.to_s.gsub(/(?<=\d)(?=(\d{3})+\z)/, ",")} characters.".freeze

    module_function

    def type_of(value)
      case value
      when nil then :blank
      when String then :text
      when BigDecimal then :number
      when true, false then :boolean
      when Date then :date
      when Time then :datetime
      when Array then :list
      end
    end

    # A field's stored value as a formula value. Bad data becomes an error.
    def input(raw, name)
      case raw
      when nil, true, false, Time then raw
      when "" then nil
      when String then raw
      when Integer then BigDecimal(raw)
      when BigDecimal, Float then finite(raw, name)
      when DateTime then raw.to_time
      when Date then raw
      when Array then raw.flat_map { |item| input(item, name).then { |value| value.is_a?(Array) ? value : [ value ] } }.compact
      when Error then fail!(raw.kind, "#{name} has an error: #{raw.root}", root: raw.root)
      else fail!(:value, "#{name} holds a value that a formula cannot read.")
      end
    end

    def finite(number, name)
      return clean(BigDecimal(number.to_s)) if number.finite?
      fail!(:value, "#{name} holds a number that a formula cannot read.")
    end

    # A number without a minus sign on zero.
    def clean(number)
      number.zero? ? BigDecimal(0) : number
    end

    # A list of one value stands for that value, and an empty list for blank.
    # Blanks in a list do not count.
    def scalar(value, from)
      return value unless value.is_a?(Array)
      items = value.compact
      return items.first if items.size <= 1
      fail!(:list, "#{Label.sentence(from)} has #{items.size} values where one is needed. " \
        "Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one.")
    end

    # The value if it is of `kind`, nil if blank, otherwise an error.
    def expect(value, from, kind)
      value = scalar(value, from)
      return value if value.nil? || type_of(value) == kind
      type_error(value, from, NAMES.fetch(kind))
    end

    def type_error(value, from, wanted, in_list: false)
      what = NAMES.fetch(type_of(value))
      if in_list
        fail!(:type, "#{Label.sentence(from)} has a value that is #{what}, not #{wanted}.")
      end
      fail!(:type, "#{Label.sentence(from)} is #{what}, not #{wanted}.")
    end

    # Any value as text, for & and CONCAT. A list's values are joined with ", ".
    def to_text(value)
      case value
      when nil then ""
      when String then value
      when BigDecimal then clean(value).to_s("F").delete_suffix(".0")
      when true then "TRUE"
      when false then "FALSE"
      when Date then value.iso8601
      when Time then value.strftime("%Y-%m-%d %H:%M")
      when Array then join(value.compact.lazy.map { |item| to_text(item) }, ", ")
      end
    end

    # Pieces of text as one, joined once; an error as soon as they are past
    # MAX_TEXT together, before any of it is copied.
    def join(pieces, separator = "")
      length = -separator.length
      kept = pieces.each_with_object([]) do |piece, all|
        length += separator.length + piece.length
        fail!(:too_long, TOO_LONG) if length > MAX_TEXT
        all << piece
      end
      kept.join(separator)
    end

    def divide(dividend, divisor)
      dividend.div(divisor, DIVISION_DIGITS)
    end

    def fail!(kind, message, root: message)
      raise Failure.new(Error.new(kind, message, root:))
    end
  end
end

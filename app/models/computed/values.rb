# The one place datum's field types meet the formula engine's value types:
# what kind of value each field gives a formula, a row's stored value as a
# formula reads it, and a formula's result as it is stored in vals.
module Computed::Values
  # The engine's value type of each field type. A date with a time, a
  # rollup and a formula decide theirs from their options (value_type).
  TYPES = {
    "text" => :text, "long_text" => :text, "url" => :text, "email" => :text, "phone" => :text,
    "single_select" => :text, "person" => :text,
    "number" => :number, "currency" => :number, "percent" => :number, "autonumber" => :number,
    "checkbox" => :boolean,
    "date" => :date, "created_time" => :datetime, "updated_time" => :datetime,
    "multi_select" => :list, "attachment" => :list, "link" => :list, "lookup" => :list
  }.freeze

  module_function

  def value_type(field)
    case field.type
    when "date" then field.options["include_time"] ? :datetime : :date
    when "rollup", "formula" then field.value_type.value_kind
    else TYPES.fetch(field.type, :any)
    end
  end

  # The fields as the engine sees them: id is the field's key.
  def formula_fields(fields) = fields.map { Formula::Field.new(id: it.key, name: it.name, type: value_type(it)) }

  # A row's value of field as a formula reads it. titles: { row id => title }
  # of the rows its link fields name (rows in the trash left out).
  def input(field, row, titles: {})
    case field.type
    when "created_time" then row.created_at&.utc
    when "updated_time" then row.updated_at&.utc
    when "link" then Array(row.values[field.key]).filter_map { titles[it] }
    else from_stored(field, row.values[field.key])
    end
  end

  # A value as stored in vals (or sent as JSON) as a formula reads it.
  def from_stored(field, value)
    return error(value) if Field::Types::Computed.error?(value)
    return nil if value.nil?

    case field.type
    when "checkbox" then value == true
    when "date", "created_time", "updated_time" then time_or_date(value, value_type(field))
    when "single_select", "multi_select" then names(field, value)
    when "person" then field.value_type.text(value).presence
    when "attachment" then Array(value).map { ActiveStorage::Blob.find_signed(it)&.filename&.to_s || "file" }
    when "lookup"
      target = field.value_type.target_field
      Array(value).flat_map { item = target ? from_stored(target, it) : it; item.is_a?(Array) ? item : [ item ] }
    when "rollup", "formula" then typed(value, value_type(field))
    else value
    end
  end

  # Numbers are stored to this many significant digits, below LARGEST, so a
  # stored number reads back exactly (as Field::Types::Number keeps them).
  DIGITS = 15
  LARGEST = BigDecimal(10)**DIGITS
  TOO_LARGE = "The result is too large to store: it must be less than 1,000,000,000,000,000 either side of zero."
  NOT_A_NUMBER = "The result is not a number that can be stored."
  # Text a formula gives is at most as long as a long text field holds.
  LONGEST_TEXT = Field::Types::LongText::MAXIMUM
  TOO_LONG = "The result is too long: a formula's text can be at most #{LONGEST_TEXT.to_fs(:delimited)} characters."

  # A formula's result as stored: numbers as JSON numbers (15 significant
  # digits), dates as ISO 8601 text, an error as a hash. nil is blank.
  # Never raises: a value that cannot be stored becomes an error value.
  def stored(result)
    case result
    when nil then nil
    when ::Formula::Error then { "error" => result.message, "kind" => result.kind.to_s, "root" => result.root }
    when BigDecimal then stored_number(result)
    when String then result.empty? ? nil : (result.length > LONGEST_TEXT ? failure(TOO_LONG) : result)
    when true, false then result
    when Time then result.utc.iso8601
    when Date then result.iso8601
    when Array
      items = result.map { stored(it) }.compact
      failed = items.find { Field::Types::Computed.error?(it) }
      failed || (items.sum { it.is_a?(String) ? it.length : 0 } > LONGEST_TEXT ? failure(TOO_LONG) : items.presence)
    else result.to_s
    end
  end

  # A number as stored: an integer when whole, otherwise a float, rounded to
  # DIGITS significant digits; an error value when it is too large or not a
  # finite number.
  def stored_number(number)
    return nil if number.nil?

    number = BigDecimal(number.to_s) unless number.is_a?(BigDecimal)
    return failure(NOT_A_NUMBER) unless number.finite?
    return 0 if number.zero?

    rounded = BigDecimal(number.round(DIGITS - number.exponent).to_s)
    return failure(TOO_LARGE) if rounded.abs >= LARGEST

    rounded.frac.zero? ? rounded.to_i : rounded.to_f
  rescue ArgumentError, FloatDomainError, TypeError
    failure(NOT_A_NUMBER)
  end

  def failure(sentence)
    { "error" => sentence, "kind" => "value", "root" => sentence }
  end

  def error(value)
    ::Formula::Error.new(value["kind"].to_s.presence&.to_sym || :value, value["error"].to_s, root: value["root"].presence || value["error"].to_s)
  end

  def typed(value, kind)
    case kind
    when :date, :datetime then value.is_a?(String) ? time_or_date(value, kind) : value
    when :list then Array(value).map { it }
    else value
    end
  end

  def time_or_date(value, kind)
    return value unless value.is_a?(String)

    kind == :datetime ? Time.iso8601(value).utc : Date.iso8601(value[0, 10])
  rescue ArgumentError
    nil
  end

  def names(field, value)
    by_id = field.value_type.choices.to_h { [ it["id"], it["name"] ] }
    found = Array(value).filter_map { by_id[it] }
    field.type == "single_select" ? found.first : found
  end
end

# Through one link field of this table, one field of the linked rows reduced
# to one value: sum, average, min, max, count (the linked rows) or count
# filled (those with a value). Rows in the trash do not count. Kept in vals
# as a cache, like a lookup.
#
# Options: link, field and function; decimals and format (number, currency
# or percent) say how the number is shown.
class Field::Types::Rollup < Field::Type
  include Field::Types::Computed
  include Field::Types::Through

  FUNCTIONS = {
    "sum" => "Sum", "average" => "Average", "min" => "Smallest", "max" => "Largest",
    "count" => "Count of linked rows", "count_filled" => "Count of linked rows with a value"
  }.freeze
  NUMBERS = %w[number currency percent autonumber rollup].freeze
  DATES = %w[date created_time updated_time].freeze

  def self.option_specs
    [ { name: "link", label: "Link field", kind: :link, default: nil },
      { name: "field", label: "Field to roll up", kind: :linked_field, default: nil },
      { name: "function", label: "Function", kind: :function, default: "sum" },
      { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: nil },
      { name: "format", label: "Show as", kind: :number_format, default: "number" } ]
  end

  def clean_options(raw, current: {})
    link, target = through(raw, current)
    given = options_hash(raw)
    function = (given["function"].presence || current["function"] || "sum").to_s
    invalid "rolls up with #{FUNCTIONS.keys.to_sentence(last_word_connector: " or ")}, not #{function.truncate(20)}" unless FUNCTIONS.key?(function)
    check_target(target, function)
    decimals = clean_integer_option(self.class.option_specs[3], given.key?("decimals") ? given["decimals"] : current["decimals"])
    format = (given["format"].presence || current["format"] || "number").to_s
    invalid "shows its number as number, currency or percent" unless format.in?(%w[number currency percent])
    { "link" => link.key, "field" => target.key, "function" => function, "decimals" => decimals, "format" => format }.compact
  end

  def function = options["function"] || "sum"

  def counts? = function.start_with?("count")

  # min and max of dates give a date; everything else a number.
  def value_kind
    return :number if counts?

    target = target_field
    return :number unless target
    return :date if target.type == "date" && !target.options["include_time"]
    return :datetime if target.type.in?(DATES)
    return :date if target.type == "formula" && target.options["result_type"] == "date"
    return :datetime if target.type == "formula" && target.options["result_type"] == "datetime"

    :number
  end

  # The value of the linked rows' values (each as stored; blanks are nil).
  def reduce(values)
    return values.size if function == "count"
    return values.count { filled?(it) } if function == "count_filled"

    failed = values.find { error?(it) }
    return Field::Types::Through.passed_on(target_field, failed) if failed

    usable = values.reject(&:nil?)
    return nil if usable.empty?
    return earliest_or_latest(usable) if value_kind != :number

    numbers = usable.flat_map { Array(it) }.filter_map { number(it) }
    return nil if numbers.empty?

    result =
      case function
      when "sum" then numbers.sum
      when "average" then numbers.sum.div(numbers.size, Formula::DIVISION_DIGITS)
      when "min" then numbers.min
      when "max" then numbers.max
      end
    Computed::Values.stored_number(result)
  end

  private
    # min and max of dates and times compare as dates and times, not as text;
    # the value kept is the one stored.
    def earliest_or_latest(values)
      kind = value_kind
      dated = values.filter_map { |value| (moment = Computed::Values.time_or_date(value, kind)) && [ moment, value ] }
      return nil if dated.empty?

      (function == "min" ? dated.min_by(&:first) : dated.max_by(&:first)).last
    end

    def filled?(value) = !(value.nil? || value == [] || value == false || value == "")

    def number(value)
      case value
      when Integer, BigDecimal then BigDecimal(value)
      when Float then value.finite? ? BigDecimal(value.to_s) : nil
      end
    end

    def check_target(target, function)
      return if function.start_with?("count")

      numeric = target.type.in?(NUMBERS) || (target.type == "formula" && target.options["result_type"] == "number")
      datelike = target.type.in?(DATES) || (target.type == "formula" && target.options["result_type"].in?(%w[date datetime]))
      return if numeric || (datelike && function.in?(%w[min max]))

      invalid "cannot take the #{FUNCTIONS.fetch(function).downcase} of #{target.name}, which is not a number"
    end
end

# The one interface every field type shares. A type is bound to one field
# and answers:
#
#   cast(raw, row:)   a submitted value to the stored JSON value (nil: blank),
#                     raising Invalid with a sentence that names the field
#   read(row)         the stored value of a row
#   format(value)     the value as a member reads it
#   json(value)       the value as the grid and the API send it
#   text(value)       plain text, what a retype converts from
#   option_specs      the options it has (for the field form)
#   operators         the filter operators it supports; sortable? for sorts
#   cell              the grid's cell type that draws and edits it (its name)
#
# Filters and sorts compile to SQL here, from the field's own key and these
# fixed fragments; nothing from a request reaches the SQL but bound values.
class Field::Type
  # A refused value or option. The message is a sentence naming the field.
  class Invalid < StandardError; end

  # Operators a view's filter takes but a rule's condition does not: a
  # relative date (#77) moves with the clock, and nothing "becomes" it.
  VIEW_ONLY_OPERATORS = %w[within].freeze

  # The SQL each comparison operator compiles to, so an operator from a request
  # is only ever a key into this list.
  COMPARISONS = { "=" => "=", "<" => "<", "<=" => "<=", ">" => ">", ">=" => ">=" }.freeze

  class << self
    def label = name.demodulize.underscore.humanize # "Single select"

    def operators = %w[is_empty is_not_empty]

    def sortable? = true

    # The operators a rule's condition may use (Rules::Settings).
    def rule_operators = operators - VIEW_ONLY_OPERATORS

    # Values set by datum, refused when submitted.
    def system? = false

    # Whether cast takes the writer's access (a link: rows a member may see).
    def takes_access? = false

    # The grid's cell type for this field type (app/javascript/grid/cells).
    def cell = name.demodulize.underscore

    # [{ name:, label:, kind: :integer | :text | :boolean | :choices, default: }]
    def option_specs = []
  end

  attr_reader :field

  delegate :key, :options, to: :field
  delegate :label, :operators, :sortable?, :system?, :option_specs, :cell, to: :class

  def rule_operators = operators - VIEW_ONLY_OPERATORS

  def initialize(field)
    @field = field
  end

  # Cleans options submitted for this type (current: the field's options now),
  # keeping only those it describes; one left empty keeps its current value or
  # the type's default. Raises Invalid with a sentence.
  def clean_options(raw, current: {})
    raw = options_hash(raw)
    option_specs.to_h do |spec|
      name = spec[:name]
      given = raw[name].to_s.strip.empty? ? current.fetch(name, spec[:default]) : raw[name]
      [ name, clean_option(spec, given) ]
    end
  end

  def cast(raw, row: nil) = raise(NotImplementedError)

  def read(row) = row.values[key]

  def format(value) = value.nil? ? "" : value.to_s

  def json(value) = value

  def text(value) = format(value)

  # The value a form input starts with.
  def input(value) = text(value)

  # Retyping: this type's value for another type's stored value, or nil when
  # it will not convert.
  def convert(value, from:)
    return nil if value.nil?

    cast(from.text(value))
  rescue Invalid
    nil
  end

  # Options as sent with the field (a type may keep counters to itself).
  def public_options = options

  # The SQL for this field's value in a row of the pages table. The key
  # matches Field::KEY_FORMAT, so it is safe in a JSON path.
  def sql
    raise ArgumentError, "bad field key #{key.inspect}" unless key.to_s.match?(Field::KEY_FORMAT)

    "json_extract(pages.vals, '$.\"#{key}\"')"
  end

  def sort_sql = sql

  # What rows are grouped by: the value (M6: a computed field keeps its
  # errors in a group of their own, apart from the blanks).
  def group_sql = sql

  # [sql fragment, *bound values] for a declared operator and its operand.
  def filter_sql(op, raw)
    case op
    when "is_empty" then [ "#{sql} IS NULL" ]
    when "is_not_empty" then [ "#{sql} IS NOT NULL" ]
    when "is", "=" then [ "#{sql} = ?", operand(raw) ]
    when "is_not", "!=" then [ "(#{sql} IS NULL OR #{sql} != ?)", operand(raw) ]
    when *COMPARISONS.keys then [ "#{sql} #{COMPARISONS.fetch(op)} ?", operand(raw) ]
    when "is_any_of" then [ "#{sql} IN (?)", operands(raw) ]
    when "is_none_of" then [ "(#{sql} IS NULL OR #{sql} NOT IN (?))", operands(raw) ]
    else raise ArgumentError, "#{op} is not an operator of #{label}"
    end
  end

  private
    # Options as a plain hash with string keys; anything else is refused.
    def options_hash(raw)
      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      return {} if raw.nil?
      raise Invalid, "The options of #{field.name.presence || "a field"} must be an object of names and values." unless raw.is_a?(Hash)

      raw.stringify_keys
    end

    def invalid(phrase)
      raise Invalid, "#{field.name} #{phrase}."
    end

    # A filter's value, cast like a submitted one; a blank one is refused.
    def operand(raw)
      value = cast(raw)
      invalid "needs a value to compare with" if value.nil?
      value
    end

    def operands(raw)
      list = Array(raw).map { operand(it) }
      invalid "needs at least one value to compare with" if list.empty?
      list
    end

    # Each option by its kind; a list or an object where a flag or text goes
    # is refused, not turned into one.
    def clean_option(spec, given)
      if spec[:kind].in?(%i[boolean integer text]) && (given.is_a?(Hash) || given.is_a?(Array))
        raise Invalid, "#{spec[:label]} must be #{spec[:kind] == :boolean ? "true or false" : spec[:kind] == :integer ? "a whole number" : "text"}."
      end

      case spec[:kind]
      when :boolean then ActiveModel::Type::Boolean.new.cast(given) || false
      when :integer then clean_integer_option(spec, given)
      when :text
        text = given.to_s.strip
        raise Invalid, "#{spec[:label]} is longer than #{spec[:maximum]} characters." if spec[:maximum] && text.length > spec[:maximum]
        text
      else given
      end
    end

    def clean_integer_option(spec, given)
      return nil if given.blank?

      number = Integer(given.to_s, 10)
      raise ArgumentError unless spec[:range].cover?(number)
      number
    rescue ArgumentError, TypeError
      raise Invalid, "#{spec[:label]} must be a whole number from #{spec[:range].min} to #{spec[:range].max}."
    end
end

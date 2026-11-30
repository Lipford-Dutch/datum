# A value worked out from other fields of the same row by a formula (the
# engine in lib/formula). The options hold the formula in canonical form,
# with field keys in its braces, so renaming a field never changes what is
# stored; Formula.display shows it with the current names. The result type
# the engine infers decides how the value is drawn, filtered and sorted;
# decimals and format (number, currency or percent) say how a number is
# shown. Kept in vals as a cache the write path refreshes.
#
# Options: formula (canonical), result_type (from the engine), decimals,
# format, and broken: the sentence every row shows while a field the formula
# reads is deleted.
class Field::Types::Formula < Field::Type
  include Field::Types::Computed

  RESULT_TYPES = %w[number text boolean date datetime list any].freeze

  def self.option_specs
    [ { name: "formula", label: "Formula", kind: :formula, default: nil },
      { name: "decimals", label: "Decimal places", kind: :integer, range: 0..10, default: nil },
      { name: "format", label: "Show numbers as", kind: :number_format, default: "number" } ]
  end

  # Compiles the formula (written with field names) against the table's
  # fields; a formula that does not compile is refused with the engine's
  # sentence. Loops across fields are checked by Fields::Shape, which sees
  # every table (Computed::Graph).
  def clean_options(raw, current: {})
    given = options_hash(raw)
    decimals = clean_integer_option(self.class.option_specs[1], given.key?("decimals") ? given["decimals"] : current["decimals"])
    format = (given["format"].presence || current["format"] || "number").to_s
    invalid "shows its numbers as number, currency or percent" unless format.in?(%w[number currency percent])

    compiled =
      if given.key?("formula")
        Computed::Formulas.compile_text(given["formula"].to_s, field)
      elsif current["formula"]
        Computed::Formulas.compile(field, current: current)
      end
    raise Field::Type::Invalid, "The formula is empty. Write a formula, such as {Qty} * {Price}." unless compiled

    { "formula" => compiled.canonical, "result_type" => compiled.result_type.to_s, "decimals" => decimals, "format" => format }.compact
  rescue ::Formula::SyntaxError => error
    raise Field::Type::Invalid, error.message
  end

  # The formula as the member writes it: with the fields' current names.
  def display = options["formula"] ? ::Formula.display(options["formula"], fields: Computed::Values.formula_fields(table_fields)) : ""

  def result_type = options["result_type"].to_s.presence&.to_sym || :any

  def value_kind = result_type

  # The grid's cell: a number lines up as one.
  def cell = result_type == :number ? "formula_number" : "formula"

  def broken = options["broken"]

  def format(value)
    return "Error" if error?(value)
    return value ? "TRUE" : "FALSE" if result_type == :boolean && !value.nil?

    super
  end

  private
    # TRUE and FALSE are stored as true and false; not ticked also matches FALSE.
    def value_filter_sql(op, raw)
      return super unless result_type == :boolean && op == "is"

      ActiveModel::Type::Boolean.new.cast(raw.to_s.strip.presence) ? [ "#{stored_sql} = 1" ] : [ "(#{stored_sql} IS NULL OR #{stored_sql} = 0)" ]
    end

    def table_fields = field.table ? field.table.fields.to_a : []
end

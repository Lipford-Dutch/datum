module FieldsHelper
  # [label, type] for a select of every field type, in the registry's order.
  def field_type_options
    Field::TYPES.map { [ Field.type_class(it).label, it ] }
  end

  # A short note of the options that change how a field reads: " · 2 decimal places".
  def field_options_summary(field)
    options = field.options
    notes = []
    notes << pluralize(options["decimals"], "decimal place") if options["decimals"].present?
    notes << "symbol #{options["symbol"]}" if options["symbol"].present?
    notes << "with a time, in UTC" if options["include_time"] == true
    notes << pluralize(field.value_type.choices.size, "choice") if field.value_type.respond_to?(:choices)
    notes.map { " · #{it}" }.join
  end
end

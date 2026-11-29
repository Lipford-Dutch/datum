module FieldsHelper
  # Each field type's icon (Lucide, app/assets/images/icons; docs/PLAN.md §4).
  TYPE_ICONS = {
    "text" => "type", "long_text" => "text-align-start", "number" => "hash", "currency" => "circle-dollar-sign",
    "percent" => "percent", "checkbox" => "square-check", "date" => "calendar", "single_select" => "circle-chevron-down",
    "multi_select" => "list-checks", "person" => "user", "url" => "globe", "email" => "mail", "phone" => "phone",
    "attachment" => "paperclip", "autonumber" => "list-ordered", "created_time" => "calendar-plus", "updated_time" => "calendar-sync"
  }.freeze
  GRID_ICONS = %w[ plus maximize-2 chevron-down grip-vertical ].freeze

  # { type => { label, icon } } for the grid's header and its type menus.
  def grid_types
    Field::TYPES.to_h { [ it, { label: Field.type_class(it).label, icon: TYPE_ICONS.fetch(it, "type") } ] }
  end

  # Every icon the grid draws, as templates it copies.
  def grid_icons = (TYPE_ICONS.values + GRID_ICONS).uniq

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

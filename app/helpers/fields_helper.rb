module FieldsHelper
  # Each field type's icon (Lucide, app/assets/images/icons; docs/PLAN.md §4).
  TYPE_ICONS = {
    "text" => "type", "long_text" => "text-align-start", "number" => "hash", "currency" => "circle-dollar-sign",
    "percent" => "percent", "checkbox" => "square-check", "date" => "calendar", "single_select" => "circle-chevron-down",
    "multi_select" => "list-checks", "person" => "user", "url" => "globe", "email" => "mail", "phone" => "phone",
    "attachment" => "paperclip", "autonumber" => "list-ordered", "created_time" => "calendar-plus", "updated_time" => "calendar-sync",
    "link" => "link", "lookup" => "text-search", "rollup" => "sigma", "formula" => "square-function"
  }.freeze
  GRID_ICONS = %w[ plus maximize-2 chevron-down grip-vertical ].freeze

  # { type => { label, icon } } for the grid's header and its type menus.
  def grid_types
    Field::TYPES.to_h { [ it, { label: Field.type_class(it).label, icon: TYPE_ICONS.fetch(it, "type") } ] }
  end

  # Every icon the grid draws, as templates it copies.
  def grid_icons = (TYPE_ICONS.values + GRID_ICONS).uniq

  # A field's type icon for row property sheets (DESIGN.md §1, §6).
  def field_type_icon(field)
    classes = [ "icon field-icon", ("field-icon--computed" if field.computed?) ].compact.join(" ")
    icon(TYPE_ICONS.fetch(field.type, "type"), class_name: classes)
  end

  # [label, type] for a select of every field type, in the registry's order.
  # A retype never goes to a link or a computed type (M6).
  def field_type_options(retype: false)
    types = retype ? Field::TYPES - Field::COMPUTED - %w[link] : Field::TYPES
    types.map { [ Field.type_class(it).label, it ] }
  end

  # A select option as a chip in its choice's color (DESIGN.md §6).
  def choice_chip(choice, **attributes)
    tag.span(choice["name"], **attributes, class: [ "chip chip--option chip--#{Field::Types::Choices.color(choice)}", attributes[:class] ])
  end

  # The choices a select value holds, as chips.
  def choice_chips(field, value)
    safe_join(field.value_type.chosen(value).map { choice_chip(it) }, " ")
  end

  # [label, color] for a choice's color select.
  def choice_color_options = Field::Types::Choices::COLORS.map { [ it.capitalize, it ] }

  # A short note of the options that change how a field reads: " · 2 decimal places".
  def field_options_summary(field)
    options = field.options
    notes = []
    notes << pluralize(options["decimals"], "decimal place") if options["decimals"].present?
    notes << "symbol #{options["symbol"]}" if options["symbol"].present?
    notes << "with a time, in UTC" if options["include_time"] == true
    notes << pluralize(field.value_type.choices.size, "choice") if field.value_type.respond_to?(:choices)
    notes.concat(computed_summary(field))
    notes.map { " · #{it}" }.join
  end

  # How this reader names other tables and their fields (M6): never by the
  # name of a table they may not view.
  def computed_names = @computed_names ||= Computed::Sources.new(access)

  # What a link, lookup, rollup or formula reads, in a few words (M6).
  def computed_summary(field)
    type = field.value_type
    case field.type
    when "link" then [ "to #{type.target ? computed_names.table_name(type.target) : "a deleted table"}", (type.many? ? "many rows" : "one row") ]
    when "lookup", "rollup"
      target = type.target_field
      shown = target && computed_names.visible?(target.table_id) ? target.name : Computed::Sources::HIDDEN_FIELD
      through = type.link_field && target ? "#{type.link_field.name}: #{shown}" : "a deleted field"
      [ through, (Field::Types::Rollup::FUNCTIONS[type.function]&.downcase if field.type == "rollup") ].compact
    when "formula" then [ type.display.truncate(60) ]
    else []
    end
  end
end

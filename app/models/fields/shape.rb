# Changing a table's shape: adding, renaming, reordering, deleting and
# retyping fields, and editing a select field's choices. The one object for
# all of it; each change asks Access whether the member may edit the table
# (a viewer may not), runs in one transaction, and is logged on the table
# page with the field's definition before and after. Values in rows change
# only through Rows::Write. Deleting or retyping a field, or removing a
# choice, leaves every view of the table valid (Page::Table#fit_views!).
class Fields::Shape
  # choice: the choice add_choice added or found.
  Result = Data.define(:field, :problems, :choice) do
    def ok? = problems.empty?
  end

  # What a retype would do: of the rows with a value, how many will not
  # convert (and so become blank).
  Preview = Data.define(:field, :type, :with_value, :will_not_convert)

  attr_reader :member, :table

  def initialize(member, table)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
    @access = Access.new(member)
  end

  def add(name:, type:, options: {})
    in_transaction do
      field = table.fields.new(name: name, type: type.to_s, position: next_position)
      next refused(field, field.errors.full_messages.map { "#{it}." }) unless field.validate

      field.options = field.value_type.clean_options(options)
      field.save!
      number_rows(field) if field.type == "autonumber"
      log(field, nil, field.definition)
      done(field)
    rescue Field::Type::Invalid => invalid
      refused(field, [ invalid.message ])
    end
  end

  def rename(field, name)
    in_transaction do
      before = field.definition
      field.name = name
      next refused(field, field.errors.full_messages.map { "#{it}." }) unless field.save

      log(field, before, field.definition) unless before == field.definition
      done(field)
    end
  end

  SELECTS = %w[single_select multi_select].freeze

  # A select field's choices: names, or { id, name } to keep or rename one.
  # Renaming touches no row; a removed choice is taken out of every row.
  # shown: the choice ids the member's form listed. A choice it did not
  # list (added by someone else since) is kept, after the others, and only
  # a listed one left out counts as removed. Without shown, choices is the
  # whole list.
  def update_choices(field, choices, shown: nil)
    allow!
    raise ArgumentError, "not a select field" unless field.type.in?(SELECTS)

    in_transaction do
      field.reload
      before = field.definition
      if shown
        given = Array(choices).filter_map { it.is_a?(Hash) ? it.stringify_keys["id"].presence : nil }
        choices = Array(choices) + field.value_type.choices.reject { it["id"].in?(Array(shown)) || it["id"].in?(given) }
      end
      field.options = field.value_type.clean_options({ "choices" => choices }, current: field.options)
      field.save!
      kept = field.value_type.choices.map { it["id"] }
      old = values_of(field, Page.rows.where(parent_id: table.id))
      new = old.transform_values { |value| Array(value).select { kept.include?(it) }.then { field.type == "single_select" ? it.first : it.presence } }
      writer.replace_field(table, field, new, old: old)
      table.fit_views!
      log(field, before, field.definition) unless before == field.definition
      done(field)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # Adds one choice, by name, after the others; when the field already has
  # a choice of that name (ignoring capitals) nothing changes. No other
  # choice is touched, so two members adding at once both keep theirs.
  # The result's choice is the one with that name.
  def add_choice(field, name)
    allow!
    raise ArgumentError, "not a select field" unless field.type.in?(SELECTS)

    return refused(field, [ "A choice needs a name." ]) unless name.is_a?(String) && name.squish.present?

    in_transaction do
      field.reload
      name = name.squish
      existing = field.value_type.choices.find { it["name"].casecmp?(name) }
      next done(field, choice: existing) if existing

      before = field.definition
      field.options = field.value_type.clean_options({ "choices" => field.value_type.choices + [ name ] }, current: field.options)
      field.save!
      log(field, before, field.definition)
      done(field, choice: field.value_type.choices.last)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # Puts field just before the field before (nil: last). The primary field
  # stays first.
  def move(field, before: nil)
    allow!
    return refused(field, [ "The primary field is always first." ]) if field.primary?

    in_transaction do
      others = table.fields.reload.reject { it.id == field.id }
      index = others.index { it.id == before&.id } || others.size
      index = 1 if index.zero? # never before the primary field
      before_position = field.position
      others.insert(index, field)
      others.each_with_index { |each, position| each.update_column(:position, position) if each.position != position || each == field }
      log(field, { "position" => before_position }, { "position" => field.reload.position }) unless before_position == field.position
      done(field)
    end
  end

  def delete(field)
    allow!
    return refused(field, [ "The primary field cannot be deleted: its value is each row's title." ]) if field.primary?

    in_transaction do
      writer.remove_field(table, field)
      log(field, field.definition, nil)
      field.destroy!
      table.fit_views!
      done(field)
    end
  end

  # How many rows have a value in field, and how many of those will not
  # convert to type with options. Changes nothing.
  def preview_retype(field, type:, options: {})
    allow!
    target = retyped(field, type, options)
    old = values_of(field, Page.rows.where(parent_id: table.id))
    new = convert(field, target, old)
    Preview.new(field: field, type: target, with_value: old.count { |_, value| !value.nil? },
      will_not_convert: old.count { |id, value| !value.nil? && new[id].nil? })
  end

  # Converts every value to type with options, blanking those that will not
  # convert, all logged. The primary field keeps its type.
  def retype(field, type:, options: {})
    allow!
    return refused(field, [ "The primary field is always text: its value is each row's title." ]) if field.primary?

    in_transaction do
      before = field.definition
      source = field.value_type
      target = retyped(field, type, options)
      old = values_of(field, Page.rows.where(parent_id: table.id))
      new = convert(field, target, old)
      field.update!(type: target.field.type, options: target.field.options)
      new = autonumbers_for(field, old.keys) if field.type == "autonumber"
      new = old.transform_values { nil } if target.system? && field.type != "autonumber"
      writer.replace_field(table, field, new, old: old, files: source.is_a?(Field::Types::Attachment))
      table.fit_views!
      log(field, before, field.definition)
      done(field)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  private
    attr_reader :access

    def allow!
      raise Access::Denied, "#{member&.name || "Nobody"} may not change the fields of #{table.name}" unless access.allow?(:edit, table)
    end

    def writer = @writer ||= Rows::Write.new(member)

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the table as it is now.
    def in_transaction
      Field.transaction do
        Field.uncached do
          table.reload
          allow!
          yield
        end
      end
    end

    def done(field, choice: nil)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(Rows::Write.stream(table), { event: :fields, row: nil, changed: {}, by: member.id }) }
      Result.new(field: field, problems: [], choice: choice)
    end

    def refused(field, problems) = Result.new(field: field, problems: problems, choice: nil)

    def next_position = (Field.where(table_id: table.id).maximum(:position) || -1) + 1

    # A copy of field with the new type and cleaned options, to convert with.
    # Retyping to a select with no choices given keeps a select's choices, or
    # makes one choice per distinct value, so text becomes choices, not blanks.
    def retyped(field, type, options)
      raise Field::Type::Invalid, "#{type.to_s.humanize} is not a field type." unless Field.type_class(type.to_s)

      copy = Field.new(table: table, name: field.name, type: type.to_s, key: field.key, primary: field.primary?) # never saved
      current = type.to_s == field.type ? field.options : {}
      copy.options = copy.value_type.clean_options(options, current: current)
      if copy.type.in?(SELECTS) && copy.value_type.choices.empty?
        copy.options =
          if field.type.in?(SELECTS)
            copy.value_type.clean_options({ "choices" => field.value_type.choices }, current: field.options)
          else
            copy.value_type.clean_options({ "choices" => choice_names(field) }, current: {})
          end
      end
      copy.value_type
    end

    # The distinct texts of a field's values, split on commas for multi select.
    def choice_names(field)
      type = field.value_type
      values_of(field, Page.rows.where(parent_id: table.id)).values.compact
        .flat_map { type.text(it).split(",") }.map(&:squish).reject(&:empty?)
        .uniq(&:downcase).first(Field::Types::Choices::MAXIMUM)
    end

    # { row id => value } for every row of the table, trashed rows included
    # (a restore brings them back).
    def values_of(field, rows)
      type = field.value_type
      rows.select(:id, :kind, :vals, :created_at, :updated_at).to_a.to_h { [ it.id, type.read(it) ] }
    end

    def convert(field, target, old)
      source = field.value_type
      old.transform_values { target.convert(it, from: source) }
    end

    # Retyping to autonumber numbers every row in table order.
    def autonumbers_for(field, ids)
      order = Page.where(id: ids).order(:position, :id).pluck(:id)
      field.update!(options: field.options.merge("last" => order.size))
      order.each_with_index.to_h { |id, index| [ id, index + 1 ] }
    end

    def number_rows(field)
      ids = Page.rows.where(parent_id: table.id).pluck(:id)
      writer.replace_field(table, field, autonumbers_for(field, ids), old: {})
    end

    # The table's own log; its activity panel hears of it (M10).
    def log(field, before, after)
      Change.create!(page: table, field_key: field.key, old_value: before, new_value: after, member: member)
      Activity::Signal.new(table).send_after_commit
    end
end

# Part of Fields::Shape: lookups, rollups and formulas. A change that would
# close a loop among them, on this table or across tables, is refused with
# the engine's sentence naming the fields (Computed::Graph). Whatever reads a
# field whose values change in every row (a retype, a removed choice) is
# worked out again; a field deleted leaves what read it showing an error
# that names it, and readers lists those fields for the warning before.
module Fields::Shape::Computed
  # Changes a computed field's options (what it reads, how it shows its
  # number) or a link's "many". What it reads changing works out the whole
  # table again: at once, or in a BulkTask the result names.
  def update_options(field, options)
    allow!
    return refused(field, [ "#{field.name} has no options to change here." ]) unless field.computed? || field.link?

    in_transaction do
      field.reload
      before = field.definition
      cleaned = field.value_type.clean_options(options, current: field.options)
      cleaned = field.options.slice("table", "partner").merge(cleaned) if field.link?
      check_single!(field, cleaned) if field.link?
      check_sources!(field, cleaned)
      check_loops!(field, cleaned) if field.computed?
      reading = field.computed? && cleaned.except("decimals", "format") != field.options.except("decimals", "format", "broken")
      field.update!(options: cleaned)
      table.fit_views! # a formula giving another kind of value filters and sorts differently
      log(field, before, field.definition) unless before == field.definition
      done(field, tasks: reading ? writer.recalculate_fields(table, [ field.key ]) : [])
    rescue Field::Type::Invalid, Formula::LoopError => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # The names of the computed fields that read field, on this table and on
  # others (named with their table), and of a link's partner's readers.
  def readers(field)
    found = readers_of(field)
    partner = field.link? ? field.value_type.partner : nil
    found += readers_of(partner) if partner
    found.uniq.map { it.table_id == table.id ? it.name : names.field_name(it) }.uniq
  end

  private
    # A member may make a field read only what they may see themselves.
    def check_sources!(field, options)
      return if Computed::Sources.new(access).allowed?(field, options: options)

      raise Field::Type::Invalid, "#{field.name.presence || "This field"} would show data you do not have access to. Choose fields you can see."
    end

    def check_loops!(field, options)
      Computed::Graph.check!(field, options: options)
    end

    # Retyping to or from a computed type or a link would need a rule for
    # every value; a new field does it plainly.
    def refuse_computed_retype!(field, type)
      return unless field.computed? || field.link? || type.to_s.in?(Field::COMPUTED + [ "link" ])

      raise Field::Type::Invalid, "#{field.name} cannot change to or from a link, lookup, rollup or formula. Add a new field instead."
    end

    # The computed fields reading field: formulas of its table that name it,
    # lookups and rollups through it (a link), and those on other tables
    # that read it.
    def readers_of(field) = Computed::Readers.of(field)

    # Before field goes: each reader is marked broken, with a sentence naming
    # it, so every row shows that error until the reader is changed. Answers
    # the tables to work out again.
    def break_readers(field)
      Computed::Readers.break(field, ->(reader) do
        what = reader.type == "formula" ? "this formula reads it. Change the formula to take it out" : "#{reader.name} reads it. Choose another field"
        "#{field.name} was deleted, and #{what}."
      end)
    end

    def recalculate_after_delete(tables)
      tables.compact.uniq(&:id).filter_map { writer.recalculate_table(it.reload, :all) }
    end

    # After field's values changed in every row: its readers, here and on
    # linked tables. A formula reading it may now give another kind of value.
    def reread_by_readers(field)
      Field.where(table_id: table.id, type: "formula").find_each do |formula|
        compiled = Computed::Formulas.compile(formula, fields: table.fields.reload.to_a)
        next unless compiled.dependencies.include?(field.key) && compiled.result_type.to_s != formula.options["result_type"]

        formula.update!(options: formula.options.merge("result_type" => compiled.result_type.to_s))
      rescue Formula::SyntaxError
        next
      end
      table.fit_views!
      writer.recalculate_fields(table, [ field.key ])
    end
end

# Part of Fields::Shape#update_choices: formulas compare a select's value
# with a choice's name, so when choices are renamed every formula that reads
# the field and quotes an old name is rewritten to the new one, in the same
# transaction (Formula::Rewrite, through the formula's own syntax tree): the
# formulas of its table, and those of any table that reads the field through
# a lookup (one link away: a lookup cannot show another lookup). Only a
# text compared with the field itself is rewritten (#126); a formula that
# reads the field some other way (MID({Stage}, 1, 4) = "Open") keeps that
# text and is listed in to_check, for the member to look at. A formula that
# does not read the field keeps its text, and so does a rollup, which has
# no text to compare.
class Fields::Shape::ChoiceRenames
  # field: saved with its new choices; before: its definition before.
  def initialize(field, before)
    @field = field
    was = Array(before.dig("options", "choices")).to_h { [ it["id"], it["name"] ] }
    @pairs = field.value_type.choices.filter_map { |choice| [ was[choice["id"]], choice["name"] ] if was[choice["id"]] && was[choice["id"]] != choice["name"] }
  end

  # [old name, new name] for each choice renamed. to_check: after
  # rewrite_formulas, the formulas that read the field another way, or keep
  # an old name, in field order.
  attr_reader :pairs, :to_check

  # Rewrites the formulas and answers them, in field order; each one is
  # yielded with its definition before, to log.
  def rewrite_formulas(&logged)
    @to_check = []
    return [] if pairs.empty?

    readings.flat_map do |table_id, key|
      formulas(table_id).filter_map { |formula| rewrite(formula, key, &logged) }
    end
  end

  private
    # [table id, field key] for each field whose value is this field's
    # choice names: the field itself, and every lookup of it.
    def readings
      lookups = Field.where(type: "lookup").select { it.options["field"] == @field.key }
      [ [ @field.table_id, @field.key ] ] + lookups.map { [ it.table_id, it.key ] }
    end

    def rewrite(formula, key, &logged)
      plan = Formula::Rewrite.choices(formula.options["formula"].to_s, pairs, reading: key)
      @to_check << formula if plan&.check
      text = plan&.text
      return unless text

      was = formula.definition
      formula.update!(options: formula.options.merge("formula" => text))
      logged.call(formula, was)
      formula
    rescue Formula::SyntaxError
      nil # a formula that cannot be read is already showing its error
    end

    def formulas(table_id) = Field.where(table_id: table_id, type: "formula").order(:position, :id).to_a
end

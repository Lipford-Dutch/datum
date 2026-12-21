# Part of Fields::Shape#update_choices: formulas compare a select's value
# with a choice's name, so when choices are renamed every formula of the
# table that reads the field and quotes an old name is rewritten to the new
# one, in the same transaction (Formula::Rewrite, through the formula's own
# syntax tree). A formula that does not read the field keeps its text.
class Fields::Shape::ChoiceRenames
  # field: saved with its new choices; before: its definition before.
  def initialize(field, before)
    @field = field
    was = Array(before.dig("options", "choices")).to_h { [ it["id"], it["name"] ] }
    @pairs = field.value_type.choices.filter_map { |choice| [ was[choice["id"]], choice["name"] ] if was[choice["id"]] && was[choice["id"]] != choice["name"] }
  end

  # [old name, new name] for each choice renamed.
  attr_reader :pairs

  # Rewrites the formulas and answers them, in field order; each one is
  # yielded with its definition before, to log.
  def rewrite_formulas
    return [] if pairs.empty?

    formulas.filter_map do |formula|
      text = Formula::Rewrite.texts(formula.options["formula"].to_s, pairs, reading: @field.key)
      next unless text

      was = formula.definition
      formula.update!(options: formula.options.merge("formula" => text))
      yield formula, was
      formula
    rescue Formula::SyntaxError
      next # a formula that cannot be read is already showing its error
    end
  end

  private
    def formulas = Field.where(table_id: @field.table_id, type: "formula").order(:position, :id).to_a
end

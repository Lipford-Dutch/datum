# The computed fields that read a field: the formulas of its table that name
# it, the lookups and rollups reading through it (when it is a link), and
# the lookups and rollups on other tables that read it. What the warning
# before a delete or retype names, and what a delete leaves showing an error.
module Computed::Readers
  def self.of(field)
    own = Field.where(table_id: field.table_id).to_a
    formulas = own.select { it.type == "formula" && Computed::Formulas.keys_in(it.options["formula"]).include?(field.key) }
    throughs = own.select { it.type.in?(%w[lookup rollup]) && it.options["link"] == field.key }
    elsewhere = Field.where(type: %w[lookup rollup]).where.not(table_id: field.table_id).select { it.options["field"] == field.key }
    formulas + throughs + elsewhere
  end

  # Marks each reader broken with sentence, so every row shows that error
  # until the reader is changed. Answers the tables to work out again.
  def self.break(field, sentence)
    of(field).map do |reader|
      reader.update!(options: reader.options.merge("broken" => sentence.call(reader)))
      reader.table
    end
  end
end

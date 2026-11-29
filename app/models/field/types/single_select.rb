# One choice from a list. Sorts in the order of the choices.
class Field::Types::SingleSelect < Field::Type
  include Field::Types::Choices

  def self.operators = %w[is is_not is_any_of is_none_of is_empty is_not_empty]

  def cast(raw, row: nil)
    raw = raw.first if raw.is_a?(Array) && raw.size <= 1
    invalid "takes one choice" if raw.is_a?(Array) || raw.is_a?(Hash)

    choice_id(raw)
  end

  def convert(value, from:)
    value.nil? ? nil : ids_named(from.text(value), split: false).first
  end

  # Ids come from the field's own options and match ID_FORMAT; quoted all the same.
  def sort_sql
    ids = choices.map { it["id"] }.grep(ID_FORMAT)
    return sql if ids.empty?

    connection = ActiveRecord::Base.connection
    "CASE #{sql} #{ids.each_with_index.map { |id, index| "WHEN #{connection.quote(id)} THEN #{index}" }.join(" ")} END"
  end
end

# Any number of choices from a list, stored as ids in the order of the
# choices. Text names several choices separated by commas.
class Field::Types::MultiSelect < Field::Type
  include Field::Types::Choices

  def self.operators = %w[has_any_of has_all_of has_none_of is_empty is_not_empty]

  def self.sortable? = false

  def cast(raw, row: nil)
    raw = raw.values if raw.is_a?(Hash)
    items = raw.is_a?(String) ? split(raw) : Array(raw)
    invalid "takes a list of choices" unless items.all? { it.is_a?(String) || it.is_a?(Numeric) }

    ids = items.filter_map { choice_id(it) }.uniq
    order = choices.map { it["id"] }
    ids.sort_by { order.index(it) }.presence
  end

  def json(value) = value || []

  def convert(value, from:)
    return nil if value.nil?

    order = choices.map { it["id"] }
    ids_named(from.text(value), split: true).uniq.sort_by { order.index(it) }.presence
  end

  def filter_sql(op, raw)
    each = "SELECT 1 FROM json_each(pages.vals, '$.\"#{key}\"') AS chosen WHERE chosen.value IN (?)"
    case op
    when "has_any_of" then [ "EXISTS (#{each})", operands(raw) ]
    when "has_none_of" then [ "NOT EXISTS (#{each})", operands(raw) ]
    when "has_all_of"
      ids = operands(raw).uniq
      [ "(SELECT COUNT(DISTINCT chosen.value) FROM json_each(pages.vals, '$.\"#{key}\"') AS chosen WHERE chosen.value IN (?)) = ?", ids, ids.size ]
    else super
    end
  end

  private
    # A whole-text match first, so a choice with a comma in its name still matches.
    def split(text)
      return [ text ] if choices.any? { it["name"].casecmp?(text.strip) }

      text.split(",")
    end
end

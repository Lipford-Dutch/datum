# A "field changes to a value" rule's condition (M12): a field of the table,
# an operator its type declares for filters, and a value. It is the same
# SQL a view's filter compiles to (Field::Type#filter_sql), run over the
# values given instead of the pages table, so "Status is Done" in a rule
# and in a view can never mean two things.
#
#   condition.holding({ row id => { key => stored value } })  # => ids it holds for
class Rules::Condition
  # Operators that compare with nothing, and those that take a list.
  NO_VALUE = %w[is_empty is_not_empty is_error].freeze
  MANY = %w[is_any_of is_none_of has_any_of has_all_of has_none_of].freeze

  attr_reader :field, :op, :value

  def initialize(field, op, value)
    @field = field
    @op = op
    @value = value
  end

  # The ids of the rows (of { id => values }) whose values meet it, in one
  # query. Raises Field::Type::Invalid when the value no longer fits the
  # field (a choice deleted since, say).
  def holding(values_by_id)
    return [] if values_by_id.empty?

    fragment, *binds = sql
    json = JSON.generate(values_by_id.transform_keys(&:to_s))
    query = "SELECT pages.id FROM (SELECT CAST(given.key AS INTEGER) AS id, given.value AS vals FROM json_each(?) AS given) AS pages WHERE #{fragment}"
    Page.connection.select_values(Page.sanitize_sql_array([ query, json, *binds ]))
  end

  # The rows of after whose values meet it now and did not before (before:
  # { id => values } as they were; a new row's were none).
  def became_true(before, after)
    keys = after.select { |id, values| values[field.key] != before.fetch(id, {})[field.key] }
    return [] if keys.empty?

    now = holding(keys)
    return [] if now.empty?

    now - holding(keys.slice(*now).to_h { |id, _| [ id, before.fetch(id, {}) ] })
  end

  # The fragment and its bound values; raises Invalid with the field's sentence.
  def sql
    raise Field::Type::Invalid, "The field this rule watches was deleted." unless field
    raise Field::Type::Invalid, "#{field.name} cannot be compared with #{op}." unless field.value_type.rule_operators.include?(op)

    field.value_type.filter_sql(op, value)
  rescue ArgumentError
    raise Field::Type::Invalid, "#{field.name} cannot be compared with #{op}."
  end
end

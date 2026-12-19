# The one way a table's values and definitions leave the server for a
# reader (M6). A field's value, and anything that would let it be read (a
# lookup's looked-up field and its choices, a saved filter's value), go out
# only when the reader may view every table it is derived from
# (Computed::Sources); cells go through Computed::Reading, which uses the same
# rule. Every renderer asks here: the grid's JSON (rows, fields, views), the
# row page and its form, the side panel.
class Computed::Shown
  attr_reader :sources

  def initialize(access, sources: Computed::Sources.new(access))
    @sources = sources
  end

  def allowed?(field) = @sources.allowed?(field)

  # A field's definition as the grid reads it; for a field this reader may
  # not see, without what it reads from the other table, and with no
  # operators, as the query refuses to filter by it.
  def field(field)
    json = field.as_json
    return json if allowed?(field)

    json.merge(options: json[:options].except("target"), operators: [], sortable: false)
  end

  def fields(fields) = fields.map { field(it) }

  # A view as the grid reads it, without the filters, sorts and grouping on
  # fields this reader may not see (they get a sentence in place of rows).
  def view(view)
    hidden = view.table.fields.to_a.reject { allowed?(it) }.map(&:key)
    json = view.as_json
    return json if hidden.empty?

    # A group goes whole when any filter in it names such a field (#77).
    on_hidden = ->(filter) { Array(filter["any"] || [ filter ]).any? { hidden.include?(it["field"].to_s) } }
    json.merge(filters: Array(json[:filters]).reject { on_hidden.(it) },
      sorts: Array(json[:sorts]).reject { hidden.include?(it["field"].to_s) },
      group_by: (json[:group_by] if json[:group_by].nil? || !hidden.include?(json[:group_by]["field"].to_s)),
      summaries: (json[:summaries].is_a?(Hash) ? json[:summaries].except(*hidden) : {}))
  end

  # The stored values a row form starts from (and names as expected): every
  # value the reader may write, never a computed one or a link to a table
  # they may not see.
  def form_values(row, fields)
    writable = fields.reject { it.computed? || (it.link? && !allowed?(it)) }.map(&:key)
    row.values.slice(*writable)
  end
end

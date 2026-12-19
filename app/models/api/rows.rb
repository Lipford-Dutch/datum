# Rows through the API: listing with a view, filters, sorts and paging
# (Rows::Query), reading one, adding one or up to MAXIMUM_CREATE, changing
# some values, and moving one to the trash, all through Rows::Write. Fields
# are named by key or by name; values in and out are each type's JSON form.
class Api::Rows < Api::Base
  MAXIMUM_CREATE = 100

  # { view, filter, sort, offset, limit }. filter and sort are lists (or
  # JSON text of one, from a query string); sort may also be "Price,-Name".
  # A view's filters come first and the given ones are added; a given sort
  # replaces the view's.
  def list(table_id, params)
    params = input(params).only!(%w[view filter sort offset limit])
    table = find_table(:view, table_id)
    fields = table.fields.to_a
    refs = Api::FieldRefs.new(fields)
    paging = Api::Paging.new(params)
    view = (view_of(table, params["view"]) if params.key?("view"))
    filters = Array(view&.filters) + refs.query_list(listed(params["filter"], "filter") || [])
    sorts = refs.query_list(sorts_from(params["sort"])) || view&.sorts || []
    sorts = view.sorts if sorts.empty? && view
    result = Rows::Query.new(table, member: member, access: access, filters: filters, sorts: sorts, group_by: view&.group_by,
      offset: paging.offset, limit: paging.limit).result
    paging.list(json.rows(result.rows, result.fields), result.total).merge("fields" => Api::FieldRefs.names(result.fields))
  rescue Rows::Query::Invalid => invalid
    refuse!(invalid.problems)
  end

  def read(id)
    row = find_row(:view, id)
    one(row)
  end

  # Rows by id, all of one table, each as the member may read it now; 404
  # if any is out of reach.
  def read_many(ids)
    rows = ids.map { find_row(:view, it) }
    return { "data" => [], "fields" => [] } if rows.empty?

    fields = rows.first.table.fields.to_a
    { "data" => json.rows(rows, fields), "fields" => Api::FieldRefs.names(fields) }
  end

  # { values } adds one row; { rows: [{ values }] } adds up to
  # MAXIMUM_CREATE in one go, all or none: a refused value refuses them all,
  # each problem naming its row's place in the list.
  def create(table_id, params)
    params = input(params).only!(%w[values rows])
    table = find_table(:edit, table_id)
    refs = Api::FieldRefs.new(table.fields.to_a)
    refuse!([ "Send values for one row, or rows for several, not both." ]) if params.key?("values") && params.key?("rows")
    if params.key?("rows")
      list = params.list("rows", required: true)
      refuse!([ "rows holds 1 to #{MAXIMUM_CREATE} rows." ]) unless list.size.between?(1, MAXIMUM_CREATE)
      values = list.each_with_index.map { |item, index| row_values(refs, item, index) }
      results = Rows::Write.new(member).create_rows(table, values, strict: true)
      refused = results.each_with_index.flat_map { |result, index| problems_of(result, index) }
      refuse!(refused) if refused.any?
      fields = table.fields.reload.to_a
      { "data" => json.rows(results.map { it.row.reload }, fields), "fields" => Api::FieldRefs.names(fields) }
    else
      values = params.key?("values") ? params.object("values", required: true) : {} # null is refused, not a blank row
      result = Rows::Write.new(member).create(table, refs.values(values))
      refuse!(problems_of(result)) unless result.ok?
      one(result.row.reload)
    end
  end

  # { values, expected }: only the fields to change. version (If-Match) or
  # expected (the values read before) make a change someone else made
  # since a conflict (409), as in the grid.
  VERSION_FORMAT = /\A\d{1,25}\z/

  def update(id, params, version: nil)
    params = input(params).only!(%w[values expected])
    unless version.nil? || (version.is_a?(String) && version.match?(VERSION_FORMAT))
      refuse!([ { "message" => "version must be the row's version as it was read (its digits, as read_row and the ETag give it).", "field" => "version" } ])
    end
    row = find_row(:edit, id)
    refs = Api::FieldRefs.new(row.table.fields.to_a)
    values = refs.values(params.object("values", required: true))
    expected = params.key?("expected") ? refs.values(params.object("expected"), name: "expected") : nil
    result = Rows::Write.new(member).update(row, values, expected: expected, version: version)
    raise Api::Error.invalid(result.problems, status: 409) if result.conflict
    refuse!(problems_of(result)) unless result.ok?
    one(result.row.reload)
  end

  def trash(id)
    row = find_row(:edit, id)
    result = Rows::Write.new(member).trash(row)
    refuse!(result.problems) unless result.ok?
    { "data" => { "id" => row.id, "trashed" => true, "url" => json.page_url(row) }.compact }
  end

  # { rows: [{ id, values }], add: [{ values }] } — partial batch update/create
  # through Rows::Batch (up to Rows::Batch::MAXIMUM_ROWS total).
  def batch(table_id, params)
    table = find_table(:edit, table_id)
    params = input(params).only!(%w[rows add])
    fields = table.fields.to_a
    refs = Api::FieldRefs.new(fields)
    raw_rows = params.key?("rows") ? params.list("rows", required: true) : []
    raw_add = params.key?("add") ? params.list("add", required: true) : []
    refuse!([ "Send rows to update or add to create." ]) if raw_rows.empty? && raw_add.empty?
    refuse!([ "A batch can change at most #{Rows::Batch::MAXIMUM_ROWS} rows." ]) if raw_rows.size + raw_add.size > Rows::Batch::MAXIMUM_ROWS

    keyed_rows = raw_rows.each_with_index.map do |item, idx|
      refuse!([ { "message" => "Each item in rows must be an object with id and values.", "row" => idx } ]) unless item.is_a?(Hash) && item.key?("id") && item["values"].is_a?(Hash)
      row_id = input(item).integer("id", range: 1..10**18, required: true)
      { "id" => row_id, "values" => refs.values(item["values"]) }
    rescue Api::Error => error
      raise Api::Error.invalid(error.problems.map { it.merge("row" => idx) })
    end

    keyed_add = raw_add.each_with_index.map do |item, idx|
      refuse!([ { "message" => "Each item in add must be an object with values.", "row" => idx } ]) unless item.is_a?(Hash) && item["values"].is_a?(Hash)
      { "values" => refs.values(item["values"]) }
    rescue Api::Error => error
      raise Api::Error.invalid(error.problems.map { it.merge("row" => idx) })
    end

    result = Rows::Batch.new(member, table).call(rows: keyed_rows, add: keyed_add)
    refuse!(result.problems) unless result.ok?

    fields = table.fields.reload.to_a
    {
      "data" => {
        "rows" => json.rows(result.rows.map(&:reload), fields),
        "added" => json.rows(result.added.map(&:reload), fields),
        "saved" => result.saved,
        "refused" => result.refused.map { it.stringify_keys }
      },
      "fields" => Api::FieldRefs.names(fields)
    }
  end

  private
    def one(row)
      fields = row.table.fields.to_a
      { "data" => json.row(row, fields), "fields" => Api::FieldRefs.names(fields) }
    end

    def view_of(table, id)
      table.views.find_by(id: id.to_s) || refuse!([ { "message" => "This table has no view #{id.to_s.truncate(40).inspect}.", "field" => "view" } ])
    end

    # A list, or JSON text of one.
    def listed(given, name)
      return given if given.nil? || given.is_a?(Array)
      return JSON.parse(given) if given.is_a?(String) && given.strip.start_with?("[")
      return [] if given == ""

      refuse!([ { "message" => "#{name} must be a list of objects (or JSON text of one).", "field" => name } ])
    rescue JSON::ParserError
      refuse!([ { "message" => "#{name} must be JSON: a list of objects.", "field" => name } ])
    end

    # A sort list, or "Price,-Name": by these fields, a minus for highest first.
    def sorts_from(given)
      return listed(given, "sort") unless given.is_a?(String) && !given.strip.start_with?("[")

      given.split(",").map(&:strip).reject(&:empty?).map do |part|
        part.start_with?("-") ? { "field" => part.delete_prefix("-"), "direction" => "desc" } : { "field" => part, "direction" => "asc" }
      end
    end

    def row_values(refs, item, index)
      refuse!([ { "message" => "Each row is an object with values.", "row" => index } ]) unless item.is_a?(Hash) && item.keys.map(&:to_s) - [ "values" ] == []

      refs.values(item["values"] || item[:values] || {})
    rescue Api::Error => error
      raise Api::Error.invalid(error.problems.map { it.merge("row" => index) })
    end

    # A refused write's problems, each naming its field when known.
    def problems_of(result, index = nil)
      return [] if result.ok?

      by_field = result.refused.map { |key, message| { "message" => message, "field" => key, "row" => index }.compact }
      named = by_field.map { it["message"] }
      by_field + (result.problems - named).map { { "message" => it, "row" => index }.compact }
    end
end

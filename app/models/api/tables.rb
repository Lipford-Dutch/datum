# A table through the API: reading it with its fields and views, and
# changing its shape through Fields::Shape (adding a field; renaming it,
# its choices, its options or its type; deleting it), and duplicating it
# (Tables::Duplicate, #96).
class Api::Tables < Api::Base
  def read(id)
    { "data" => json.table(find_table(:view, id)) }
  end

  # { name, include_rows, copy_links }: a copy beside the table, as the
  # Duplicate dialog makes it. With rows, the task copying them comes too
  # (BulkTask as JSON); the rows arrive in the background.
  def duplicate(id, params)
    table = find_table(:edit, id)
    params = input(params).only!(%w[name include_rows copy_links])
    result = Tables::Duplicate.new(member, table).call(name: params.string("name", maximum: Page::TITLE_MAXIMUM),
      include_rows: params.boolean("include_rows") || false, copy_links: params.boolean("copy_links") != false)
    refuse!(result.problems) unless result.ok?

    { "data" => json.table(result.table), "left_out" => result.left_out, "task" => result.task&.as_json&.stringify_keys&.merge("rows" => result.task.options["rows"]) }.compact
  end

  # { name, type, options }
  def add_field(table_id, params)
    params = input(params).only!(%w[name type options])
    table = find_table(:edit, table_id)
    name = params.string("name", required: true, maximum: Field::NAME_MAXIMUM)
    type = params.string("type", required: true)
    refuse!([ { "message" => "#{type.truncate(40)} is not a field type. Types: #{Field::TYPES.join(", ")}.", "field" => "type" } ]) unless type.in?(Field::TYPES)
    field_result(shape(table).add(name: name, type: type, options: params.object("options") || {}))
  end

  # Any of { name, choices, options, type }: renamed, then its choices (a
  # select: the whole list, names or { id, name }), then its options (a
  # link, lookup, rollup or formula), then retyped (type, with options).
  def change_field(id, params)
    params = input(params).only!(%w[name choices options type])
    field = find_field(:edit, id)
    shape = shape(field.table)
    result = shape.rename(field, params.string("name", maximum: Field::NAME_MAXIMUM)) if params.key?("name")
    if ok?(result) && params.key?("choices")
      refuse!([ "choices are for a single or multi select field." ]) unless field.type.in?(Fields::Shape::SELECTS)
      result = shape.update_choices(field, params.list("choices"))
    end
    if ok?(result) && params.key?("options") && !params.key?("type")
      result = shape.update_options(field, params.object("options"))
    end
    if ok?(result) && params.key?("type")
      type = params.string("type", required: true)
      refuse!([ { "message" => "#{type.truncate(40)} is not a field type.", "field" => "type" } ]) unless type.in?(Field::TYPES)
      result = shape.retype(field, type: type, options: params.object("options") || {}) unless type == field.type && !params.key?("options")
    end
    field_result(result || Fields::Shape::Result.new(field: field.reload, problems: []))
  end

  def read_field(id)
    { "data" => json.field(find_field(:view, id)) }
  end

  def delete_field(id)
    field = find_field(:edit, id)
    result = shape(field.table).delete(field)
    refuse!(result.problems) unless result.ok?
    { "data" => { "id" => field.id, "key" => field.key, "deleted" => true } }
  end

  # Checks a formula expression against table's fields without saving it, and
  # previews its value on up to 5 rows.
  def preview_formula(table_id, params)
    table = find_table(:view, table_id)
    params = input(params).only!(%w[formula field_id name])
    formula = params.string("formula", required: true)
    field =
      if params.key?("field_id") && !params["field_id"].nil?
        table.fields.find_by(id: params.integer("field_id", range: 1..10**18), type: "formula") || raise(Api::Error.not_found("There is no such field, or you do not have access to it."))
      else
        table.fields.new(name: params.string("name", maximum: Field::NAME_MAXIMUM)&.squish.presence || "Preview", type: "formula")
      end
    check = Computed::Check.new(table, field, formula, access: access)
    { "data" => check.result.merge(preview: check.preview(5)).deep_stringify_keys }
  end

  private
    def shape(table) = Fields::Shape.new(member, table)

    def ok?(result) = result.nil? || result.ok?

    def field_result(result)
      refuse!(result.problems) unless result.ok?

      answer = { "data" => json.field(result.field.reload) }
      answer["updated_formulas"] = result.formulas if result.formulas.any? # B11: rewritten after a choice rename
      answer["updated_formulas_hidden"] = result.hidden_formulas if result.hidden_formulas.positive? # on tables this member cannot see
      answer
    end
end

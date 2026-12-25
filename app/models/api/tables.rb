# A table through the API: reading it with its fields and views, and
# changing its shape through Fields::Shape (adding a field; renaming it,
# its choices, its options or its type; deleting it), and duplicating it
# (Tables::Duplicate, #96).
class Api::Tables < Api::Base
  answers_with_tasks :add_field, :change_field, :delete_field

  def read(id)
    { "data" => json.table(find_table(:view, id)) }
  end

  # { name, include_rows, copy_links }: a copy beside the table, as the
  # Duplicate dialog makes it. With rows, the task copying them comes too
  # (as Api::Tasks reads it, with rows: how many it copies); the rows arrive
  # in the background.
  def duplicate(id, params)
    table = find_table(:edit, id)
    params = input(params).only!(%w[name include_rows copy_links])
    result = Tables::Duplicate.new(member, table).call(name: params.string("name", maximum: Page::TITLE_MAXIMUM),
      include_rows: params.boolean("include_rows") || false, copy_links: params.boolean("copy_links") != false)
    refuse!(result.problems) unless result.ok?

    { "data" => json.table(result.table), "left_out" => result.left_out, "task" => (json.task(result.task).merge("rows" => result.task.options["rows"]) if result.task) }.compact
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

  # Any of { name, choices, add_choices, remove_choices, options, type }:
  # its choices first (a select: choices, the whole list, names or { id,
  # name }; or add_choices, names or { name, color } to add), then renamed,
  # then its options (a link, lookup, rollup or formula), then retyped (type,
  # with options). A choices list that leaves out a choice the field has is
  # refused, naming it and its rows, unless remove_choices is true (#98).
  def change_field(id, params)
    params = input(params).only!(%w[name choices add_choices remove_choices options type])
    field = find_field(:edit, id)
    shape = shape(field.table)
    result = choices = (change_choices(shape, field, params) if %w[choices add_choices remove_choices].any? { params.key?(it) })
    result = shape.rename(field, params.string("name", maximum: Field::NAME_MAXIMUM)) if ok?(result) && params.key?("name")
    if ok?(result) && params.key?("options") && !params.key?("type")
      result = shape.update_options(field, params.object("options"))
    end
    if ok?(result) && params.key?("type")
      type = params.string("type", required: true)
      refuse!([ { "message" => "#{type.truncate(40)} is not a field type.", "field" => "type" } ]) unless type.in?(Field::TYPES)
      result = shape.retype(field, type: type, options: params.object("options") || {}) unless type == field.type && !params.key?("options")
    end
    field_result(result || Fields::Shape::Result.new(field: field.reload, problems: []), choices)
  end

  def read_field(id)
    { "data" => json.field(find_field(:view, id)) }
  end

  def delete_field(id)
    field = find_field(:edit, id)
    result = shape(field.table).delete(field)
    refuse!(result.problems) unless result.ok?
    with_notices({ "data" => { "id" => field.id, "key" => field.key, "deleted" => true } }, result)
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

    def change_choices(shape, field, params)
      refuse!([ "choices and add_choices are for a single or multi select field." ]) unless field.type.in?(Fields::Shape::SELECTS)
      refuse!([ "Send choices (the whole list) or add_choices (only the new ones), not both." ]) if params.key?("choices") && params.key?("add_choices")
      remove = params.boolean("remove_choices")
      refuse!([ { "message" => "remove_choices goes with choices, the list to keep.", "field" => "remove_choices" } ]) unless remove.nil? || params.key?("choices")
      return shape.add_choices(field, params.list("add_choices", required: true)) if params.key?("add_choices")

      shape.update_choices(field, params.list("choices", required: true), remove: remove || false)
    end

    def ok?(result) = result.nil? || result.ok?

    # choices: the result of the choices' change, when the request made
    # one: what it rewrote and left alone, kept through a rename after it.
    def field_result(result, choices = nil)
      refuse!(result.problems) unless result.ok?

      choices ||= result
      answer = { "data" => json.field(result.field.reload) }
      answer["updated_formulas"] = choices.formulas if choices.formulas.any? # B11: rewritten after a choice rename
      answer["updated_formulas_hidden"] = choices.hidden_formulas if choices.hidden_formulas.positive? # on tables this member cannot see
      answer["formulas_to_check"] = choices.to_check if choices.to_check.any? # #126: read the renamed field another way
      answer["formulas_to_check_hidden"] = choices.hidden_to_check if choices.hidden_to_check.positive?
      answer["skipped"] = choices.skipped if choices.skipped.any?
      notices = (choices.notices + result.notices).uniq # #103: what the change did to views' public links
      answer["notices"] = notices if notices.any?
      answer
    end

    # #103: what a field change did to views' public links (one switched
    # off, a new field kept hidden), as sentences beside the data.
    def with_notices(answer, result) = result.notices.any? ? answer.merge("notices" => result.notices) : answer
end

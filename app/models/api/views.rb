# A table's views through the API (M15): adding, reading, changing and
# deleting them through Views::Edit; a board's columns, a calendar's rows in
# a range, a view as CSV (Export::View); and a form's public link switched
# on and off. Fields are named by key or by name wherever a setting names
# one, as everywhere in the API; answers name them by key.
class Api::Views < Api::Base
  SETTINGS = %w[name layout filters sorts group_by hidden_fields field_order card_fields date_field end_date_field form].freeze
  LISTS = %w[filters sorts hidden_fields field_order card_fields].freeze

  def create(table_id, params)
    table = find_table(:edit, table_id)
    result(Views::Edit.new(member, table).create(settings(table, params)))
  end

  def read(id) = { "data" => view_json(find_view(:view, id)) }

  def update(id, params)
    view = find_view(:edit, id)
    settings = settings(view.table, params)
    refuse!([ { "message" => "A view's layout is fixed when it is made.", "field" => "layout" } ]) if settings.key?("layout")
    result(Views::Edit.new(member, view.table).update(view, settings))
  end

  def delete(id)
    view = find_view(:edit, id)
    outcome = Views::Edit.new(member, view.table).delete(view)
    refuse!(outcome.problems) unless outcome.ok?
    { "data" => { "id" => view.id, "deleted" => true } }
  end

  # A board's columns, each with its count and first cards.
  def board(id)
    view = find_view(:view, id, layout: "board")
    board = Views::Board.new(view, member)
    fields = view.table.fields.to_a
    columns = board.columns.map do |column|
      column.to_h.merge(rows: (json.rows(board.cards(column.id).rows, fields) unless column.hidden))
    end
    { "data" => { "view" => view_json(view), "field" => board.field&.key, "columns" => columns.map { it.compact.stringify_keys } } }
  rescue Rows::Query::Invalid => invalid
    refuse!(invalid.problems)
  end

  # A calendar's rows dated from (included) to (not included), a page at a time.
  def calendar(id, params)
    params = input(params).only!(%w[from to offset limit])
    view = find_view(:view, id, layout: "calendar")
    paging = Api::Paging.new(params)
    result = Views::Calendar.new(view, member).rows(from: params["from"], to: params["to"], offset: paging.offset, limit: paging.limit)
    paging.list(json.rows(result.rows, result.fields), result.total).merge("fields" => Api::FieldRefs.names(result.fields))
  rescue Rows::Query::Invalid => invalid
    refuse!(invalid.problems)
  end

  # The view as CSV, a line at a time (Export::View).
  def export(id) = Export::View.new(member, find_view(:view, id))

  # A new public link for a form (the old one stops): its token, shown once.
  def switch_on_form_link(id)
    view = find_view(:edit, id, layout: "form")
    Views::Edit.new(member, view.table).switch_on_form_link(view) or raise Api::Error.not_found
  end

  def switch_off_form_link(id)
    view = find_view(:edit, id, layout: "form")
    Views::Edit.new(member, view.table).switch_off_form_link(view)
    { "data" => { "id" => view.id, "form_link" => false } }
  end

  private
    # A view of a table this member may use at level (of layout when given); otherwise 404.
    def find_view(level, id, layout: nil)
      view = View.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
      message = "There is no such view, or you do not have access to it."
      raise Api::Error.not_found(message) unless view && (layout.nil? || view.layout == layout)

      table = Page.find_by(id: view.table_id)
      raise Api::Error.not_found(message) unless table&.table? && access.allow?(level, table)

      view.table = table
      view
    end

    def view_json(view) = json.view(view).merge("form_link" => view.form_token_digest.present?)

    def result(outcome)
      refuse!(outcome.problems) unless outcome.ok?

      { "data" => view_json(outcome.view.reload) }
    end

    # The settings sent, with every field named as its key.
    def settings(table, params)
      given = input(params).only!(SETTINGS).hash
      refs = Api::FieldRefs.new(table.fields.to_a)
      given.each_with_object({}) do |(name, value), keyed|
        refuse!([ { "message" => "#{name} must be a list.", "field" => name } ]) if LISTS.include?(name) && !value.is_a?(Array)

        keyed[name] = case name
        when "filters", "sorts" then refs.query_list(value)
        when "group_by" then value.is_a?(Hash) && value.key?("field") ? value.merge("field" => refs.find!(value["field"]).key) : value
        when "hidden_fields", "field_order", "card_fields" then value.map { refs.find!(it).key }
        when "date_field", "end_date_field" then value.nil? ? nil : refs.find!(value).key
        when "form" then form_settings(refs, value)
        else value
        end
      end
    end

    # A form's change, its field named by key or name.
    def form_settings(refs, value)
      return value unless value.is_a?(Hash) && value["field"].is_a?(Hash) && value["field"].key?("key")

      value.merge("field" => value["field"].merge("key" => refs.find!(value["field"]["key"]).key))
    end
end

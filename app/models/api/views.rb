# A table's views through the API (M15): adding, reading, changing and
# deleting them through Views::Edit; a board's columns, a calendar's rows in
# a range, a view as CSV (Export::View); a form's public link switched
# on and off; and a view's public link (#103), through Sharing as the web
# makes it. Fields are named by key or by name wherever a setting names
# one, as everywhere in the API; answers name them by key.
class Api::Views < Api::Base
  SETTINGS = %w[name layout filters sorts group_by hidden_fields field_order card_fields date_field end_date_field form
    row_height summaries frozen_fields field_widths hidden_columns collapsed_columns].freeze
  LISTS = %w[filters sorts hidden_fields field_order card_fields hidden_columns collapsed_columns].freeze
  BY_FIELD = %w[summaries field_widths].freeze # objects keyed by field
  COLUMNS = %w[hidden_columns collapsed_columns].freeze

  def create(table_id, params)
    table = find_table(:edit, table_id)
    result(Views::Edit.new(member, table).create(settings(table, params)))
  end

  def read(id) = { "data" => view_json(find_view(:view, id)) }

  # confirm_public: true to save a change that anyone with the view's live
  # public link would see (#129); without it such a change is refused.
  def update(id, params)
    view = find_view(:edit, id)
    confirmed = input(params).boolean("confirm_public")
    settings = settings(view.table, input(params).hash.except("confirm_public"), view: view)
    refuse!([ { "message" => "A view's layout is fixed when it is made.", "field" => "layout" } ]) if settings.key?("layout")
    outcome = Views::Edit.new(member, view.table, confirm_public: confirmed || false).update(view, settings)
    refuse!([ { "message" => "#{Views::Edit::PUBLIC_CHANGE} Send confirm_public: true to save it.", "field" => "confirm_public" } ]) if outcome.unconfirmed
    result(outcome)
  end

  def delete(id)
    view = find_view(:edit, id)
    outcome = Views::Edit.new(member, view.table).delete(view)
    refuse!(outcome.problems) unless outcome.ok?
    { "data" => { "id" => view.id, "deleted" => true } }
  end

  # A view's rows in its filters and sorts, as Api::Rows#list answers them
  # with view given: filter and sort add to them, and summaries: true adds
  # the view's totals.
  def rows(id, params)
    params = input(params).only!(%w[filter sort offset limit summaries])
    view = find_view(:view, id)
    Api::Rows.new(member).list(view.table_id, params.hash.merge("view" => view.id))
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

  # A new public link for a view that is not a form (the view's old one
  # stops): the share, whose token is readable once. A view that cannot be
  # shared is refused with Sharing's sentence.
  # given: the body, read once the view is found (so a view the agent may
  # not use answers 404 whatever was sent). restore: true switches the link
  # datum switched off back on, at the same address
  # (Sharing#restore_view_link); the share then has no token to answer.
  def switch_on_public_link(id, given = input({}))
    view = find_view_to_share(id)
    raise Api::Error.not_found("There is no such view, or you do not have access to it.") if view.form?

    restore = input(given).only!(%w[restore]).boolean("restore") || false
    sharing = Sharing.new(member, view.table)
    restore ? sharing.restore_view_link(view) : sharing.create_view_link(view)
  rescue Sharing::Refused => refused
    refuse!([ { "message" => refused.message } ])
  end

  def switch_off_public_link(id)
    view = find_view_to_share(id)
    Sharing.new(member, view.table).switch_off_view_link(view) unless view.form?
    { "data" => { "id" => view.id, "public_link" => false } }
  end

  private
    # A view of a table this member may use at level (of layout when given); otherwise 404.
    # A view whose public link this agent may change. One it may only read
    # answers 404, as every write a viewer may not make, saying why.
    def find_view_to_share(id)
      view = find_view(:view, id)
      raise Api::Error.not_found("Only someone who may edit this table can share its views.") unless access.allow?(:edit, view.table)

      view
    end

    def find_view(level, id, layout: nil)
      view = View.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
      message = "There is no such view, or you do not have access to it."
      raise Api::Error.not_found(message) unless view && (layout.nil? || view.layout == layout)

      table = Page.find_by(id: view.table_id)
      raise Api::Error.not_found(message) unless table&.table? && access.allow?(level, table)

      view.table = table
      view
    end

    def view_json(view) = json.view(view).merge("form_link" => view.form_token_digest.present?, "public_link" => view.live_link.present?)

    # notices: what the change did to the view's public link (#103).
    def result(outcome)
      refuse!(outcome.problems) unless outcome.ok?

      answer = { "data" => view_json(outcome.view.reload) }
      outcome.notices.any? ? answer.merge("notices" => outcome.notices) : answer
    end

    # The settings sent, with every field named as its key and every board
    # column as its choice id. view: the view changed (nil when adding one).
    def settings(table, params, view: nil)
      given = input(params).only!(SETTINGS).hash
      refs = Api::FieldRefs.new(table.fields.to_a)
      keyed = given.each_with_object({}) do |(name, value), keyed|
        refuse!([ { "message" => "#{name} must be a list.", "field" => name } ]) if LISTS.include?(name) && !value.is_a?(Array)
        refuse!([ { "message" => "#{name} must be an object of field names.", "field" => name } ]) if BY_FIELD.include?(name) && !value.is_a?(Hash)

        keyed[name] = case name
        when "filters", "sorts" then refs.query_list(value)
        when "group_by" then value.is_a?(Hash) && value.key?("field") ? value.merge("field" => refs.find!(value["field"]).key) : value
        when "hidden_fields", "field_order", "card_fields" then value.map { refs.find!(it).key }
        when "date_field", "end_date_field" then value.nil? ? nil : refs.find!(value).key
        when "form" then form_settings(refs, value)
        when "summaries" then summary_settings(refs, value)
        when "field_widths" then width_settings(refs, value)
        else value
        end
      end
      COLUMNS.each { keyed[it] = column_ids(table, view, keyed, it) if keyed.key?(it) }
      keyed
    end

    # { field => function }, each one the grid offers for that field's
    # type (Rows::Summary); null takes a field's back to its default.
    def summary_settings(refs, value)
      value.to_h do |name, function|
        field = refs.find!(name)
        unless function.nil? || (function.is_a?(String) && Rows::Summary.valid_for?(field, function))
          refuse!([ { "message" => "#{field.name} cannot be totalled with #{function.to_s.truncate(40).inspect}. It takes: #{Rows::Summary.functions_for(field).join(", ")}.", "field" => "summaries" } ])
        end
        [ field.key, function ]
      end
    end

    # { field => width in whole pixels, in View::WIDTHS }; null takes a width away.
    def width_settings(refs, value)
      value.to_h do |name, width|
        unless width.nil? || (width.is_a?(Integer) && View::WIDTHS.cover?(width))
          refuse!([ { "message" => "A width is a whole number of pixels from #{View::WIDTHS.min} to #{View::WIDTHS.max}, or null.", "field" => "field_widths" } ])
        end
        [ refs.find!(name).key, width ]
      end
    end

    # A board's columns, each named by its choice's name or id, or "none"
    # for the rows with no value, as choice ids. The board's field is the
    # one sent in group_by, else the view's, else the one a new board takes.
    def column_ids(table, view, keyed, name)
      layout = view&.layout || keyed["layout"].presence || "grid"
      refuse!([ { "message" => "#{name} are for a board.", "field" => name } ]) unless layout == "board"

      key = keyed["group_by"].is_a?(Hash) ? keyed["group_by"]["field"] : (view ? view.group_by&.dig("field") : Views::Defaults.new(table, "board").merge({})["group_by"]&.dig("field"))
      field = table.fields.find { it.key == key.to_s && it.type == "single_select" }
      refuse!([ { "message" => "#{name} need the board to group by a single select field.", "field" => name } ]) unless field

      keyed[name].map do |given|
        text = given.to_s.strip
        next View::NO_VALUE if text.casecmp?(View::NO_VALUE)

        choice = field.value_type.choices.find { it["id"] == text } || field.value_type.choices.find { it["name"].casecmp?(text) }
        choice ? choice["id"] : refuse!([ { "message" => "#{field.name} has no choice called #{text.truncate(40)}. Columns are named by choice, or \"none\" for rows with no value.", "field" => name } ])
      end
    end

    # A form's change, its field named by key or name.
    def form_settings(refs, value)
      return value unless value.is_a?(Hash) && value["field"].is_a?(Hash) && value["field"].key?("key")

      value.merge("field" => value["field"].merge("key" => refs.find!(value["field"]["key"]).key))
    end
end

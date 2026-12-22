# A table's rows. JSON (the grid): the table's fields and a block of rows
# with filters, sorts, grouping, offset and limit (up to 500), or with a
# view's filters, sorts, grouping and summaries (view=id), as this member has
# them privately (#102: QueryParams#private_view); where Find's term (q)
# shows in those rows (matches, #101: Rows::Matches), in the fields on
# screen (fields, a JSON list of keys; the view's shown fields when none
# are sent); and adding a row. A form adds a row and goes back to the
# table, where the rows are listed.
class Pages::RowsController < ApplicationController
  include PageAccess
  include QueryParams

  before_action :set_table

  def index
    respond_to do |format|
      format.html { redirect_to page_path(@table) }
      format.json do
        q = query
        if ActiveModel::Type::Boolean.new.cast(params[:summaries_only])
          result = Rows::Query.new(@table, member: Current.member, **q).summary_result
          render json: { total: result.total, groups: result.groups, summaries: result.summaries }.compact
        else
          offset = params.fetch(:offset, 0)
          summaries_config = q.delete(:summaries)
          include_summaries = summaries_config && offset.to_s == "0"
          result = Rows::Query.new(@table, member: Current.member, **q, offset: offset, limit: params.fetch(:limit, 100),
            summaries: (summaries_config if include_summaries)).result
          render json: { fields: Computed::Shown.new(access).fields(result.fields), rows: Rows::Json.rows(result.rows, result.fields, access: access),
            total: result.total, groups: result.groups, summaries: result.summaries }.compact
        end
      rescue Rows::Query::Invalid => invalid
        render json: { errors: invalid.problems }, status: :unprocessable_entity
      end
    end
  end

  def matches
    q = query.except(:summaries)
    term = params[:q].is_a?(String) ? params[:q] : ""
    result = Rows::Matches.new(@table, member: Current.member, term: term, fields: shown_keys, **q).result
    render json: result.to_h
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end

  def create
    result = Rows::Write.new(Current.member).create(@table, plain(params[:values]))
    respond_to do |format|
      format.html do
        if result.ok?
          redirect_to page_path(@table, anchor: "rows"), notice: "#{result.row.name} is added."
        else
          redirect_to page_path(@table, anchor: "rows"), alert: result.problems.to_sentence
        end
      end
      format.json do
        if result.ok?
          render json: { row: Rows::Json.row(result.row, @table.fields.to_a, access: access) }, status: :created
        else
          render json: { errors: result.problems }, status: :unprocessable_entity
        end
      end
    end
  end

  private
    def query
      if params[:view].present?
        view = private_view(@table.views.find(params[:view]))
        { filters: view.filters, sorts: view.sorts, group_by: view.group_by, summaries: view.summaries }
      else
        { filters: query_list_param(:filters), sorts: query_list_param(:sorts), group_by: group_param }
      end
    end

    def set_table
      @table = find_table(action_name.in?(%w[index matches]) ? :view : :edit, params[:page_id])
    end

    # The keys of the fields on screen, left to right: as sent, or the
    # view's (the primary field first, then its order, less its hidden ones).
    def shown_keys
      return query_list_param(:fields) if params[:fields].present?

      fields = @table.fields.to_a
      view = @table.views.find_by(id: params[:view])
      return fields.map(&:key) unless view

      view = private_view(view)
      order = view.field_order.filter_map { |key| fields.find { it.key == key } } + fields.reject { it.key.in?(view.field_order) }
      [ fields.find(&:primary?), *order.reject { it.primary? || it.key.in?(view.hidden_fields) } ].compact.map(&:key)
    end

    def group_param
      given = plain(params[:group_by])
      given.is_a?(String) && given.present? ? JSON.parse(given) : given.presence
    rescue JSON::ParserError
      raise Rows::Query::Invalid, [ "A grouping must be JSON: an object with a field and a direction." ]
    end
end

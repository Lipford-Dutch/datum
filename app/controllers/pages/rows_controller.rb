# A table's rows. JSON (the grid): the table's fields and a block of rows
# with filters, sorts, grouping, offset and limit (up to 500), or with a
# view's saved filters, sorts and grouping (view=id); and adding a row. A
# form adds a row and goes back to the table, where the rows are listed.
class Pages::RowsController < ApplicationController
  include PageAccess

  before_action :set_table

  def index
    respond_to do |format|
      format.html { redirect_to page_path(@table) }
      format.json do
        result = Rows::Query.new(@table, member: Current.member, **query, offset: params.fetch(:offset, 0), limit: params.fetch(:limit, 100)).result
        render json: { fields: Computed::Shown.new(access).fields(result.fields), rows: Rows::Json.rows(result.rows, result.fields, access: access), total: result.total, groups: result.groups }.compact
      rescue Rows::Query::Invalid => invalid
        render json: { errors: invalid.problems }, status: :unprocessable_entity
      end
    end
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
        view = @table.views.find(params[:view])
        { filters: view.filters, sorts: view.sorts, group_by: view.group_by }
      else
        { filters: list_param(:filters), sorts: list_param(:sorts), group_by: group_param }
      end
    end

    def set_table
      @table = find_table(action_name == "index" ? :view : :edit, params[:page_id])
    end

    # Filters and sorts come as JSON text in the query string; anything that
    # is not a list of objects is refused by Rows::Query with a sentence.
    def list_param(name)
      given = params[name]
      return [] if given.blank?
      return given.map { plain(it) } if given.is_a?(Array)

      JSON.parse(given.to_s)
    rescue JSON::ParserError
      raise Rows::Query::Invalid, [ "#{name.to_s.capitalize} must be JSON: a list of objects." ]
    end

    def group_param
      given = plain(params[:group_by])
      given.is_a?(String) && given.present? ? JSON.parse(given) : given.presence
    rescue JSON::ParserError
      raise Rows::Query::Invalid, [ "A grouping must be JSON: an object with a field and a direction." ]
    end
end

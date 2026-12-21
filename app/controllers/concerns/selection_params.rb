# The rows a request about a grid's selection names (#94): { row_ids } for
# the rows the grid has loaded, { view, ranges: [[first, last, first_id,
# last_id]] } for the rest, read with the filters and sorts the grid has
# (QueryParams) and the find term (q). See Rows::Selection.
module SelectionParams
  extend ActiveSupport::Concern
  include QueryParams

  included do
    rescue_from Rows::Selection::Stale do |stale|
      render json: { errors: [ stale.message ] }, status: :conflict
    end
  end

  private
    def selected_ids(table)
      view = table.views.find(params[:view]) if params[:view].present?
      Rows::Selection.new(Current.member, table, row_ids: plain(params[:row_ids]), ranges: plain(params[:ranges]),
        view: view, q: params[:q].is_a?(String) ? params[:q] : nil, **(view ? view_query_overrides(view) : {})).ids
    end
end

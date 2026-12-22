# The rows a request about a grid's selection names (#94): { row_ids } for
# the rows the grid has loaded, { view, ranges: [[first, last, first_id,
# last_id]], total } for the rest (total: the rows the grid read in the view), read with the filters, sorts and group the grid
# has (QueryParams#private_view). See Rows::Selection.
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
      view = private_view(table.views.find(params[:view])) if params[:view].present?
      Rows::Selection.new(Current.member, table, row_ids: plain(params[:row_ids]), ranges: plain(params[:ranges]),
        view: view, total: params[:total].presence, **(view ? { filters: view.filters, sorts: view.sorts } : {})).ids
    end
end

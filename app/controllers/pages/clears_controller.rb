# Clearing a selection of a view's grid: { view, ranges: [[first, last]],
# fields: [keys] }. The rows are found now, by the view as it is, and those
# are the rows cleared. Up to Rows::Clear::INLINE rows at once, answering how
# many values were cleared; more in a BulkTask, answering 202 and the task,
# whose progress then goes out on the table's stream (and Pages::TasksController
# answers for it).
class Pages::ClearsController < ApplicationController
  include PageAccess
  include QueryParams

  def create
    table = find_table(:edit, params[:page_id])
    view = table.views.find(params[:view])
    ids = Rows::Clear.ids(Current.member, view, plain(params[:ranges]), **view_query_overrides(view))
    keys = Array(plain(params[:fields])).map(&:to_s)
    # M6: fields that cannot be cleared are refused by name, as a paste refuses a cell.
    refused = Rows::Write.new(Current.member).clear_refusals(table, keys).map { |key, message| { field: key, message: message } }
    undo = {}
    outcome = Rows::Clear.start(Current.member, table, ids, keys - refused.map { it[:field] }, undo: undo)
    if outcome.is_a?(BulkTask)
      render json: { task: outcome, rows: ids.size, refused: refused }, status: :accepted
    else
      render json: { cleared: outcome, undo: undo, rows: ids.size, refused: refused }
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end
end

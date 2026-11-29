# Clearing a selection of a view's grid: { view, ranges: [[first, last]],
# fields: [keys] }. The rows are found now, by the view as it is, and those
# are the rows cleared. Up to Rows::Clear::INLINE rows at once, answering how
# many values were cleared; more in a BulkTask, answering 202 and the task,
# whose progress then goes out on the table's stream (and Pages::TasksController
# answers for it).
class Pages::ClearsController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    ids = Rows::Clear.ids(Current.member, table.views.find(params[:view]), plain(params[:ranges]))
    outcome = Rows::Clear.start(Current.member, table, ids, plain(params[:fields]))
    if outcome.is_a?(BulkTask)
      render json: { task: outcome, rows: ids.size }, status: :accepted
    else
      render json: { cleared: outcome, rows: ids.size }
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end
end

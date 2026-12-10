# POST /api/v1/tables/:table_id/rows/batch — partial batch update & add (Rows::Batch).
class Api::V1::Rows::BatchesController < Api::V1::BaseController
  skip_around_action :idempotently

  def create
    render_data(Api::Rows.new(current_agent).batch(params[:table_id], body))
  end
end

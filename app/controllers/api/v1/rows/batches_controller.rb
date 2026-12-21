# POST /api/v1/tables/:table_id/rows/batch — partial batch update & add (Rows::Batch).
class Api::V1::Rows::BatchesController < Api::V1::BaseController
  def create
    render_data(rows.batch(params[:table_id], body))
  end

  private
    def rows = Api::Rows.new(current_agent)

    # An Idempotency-Key repeat: the rows changed and added, read again as
    # the agent may read them now, with what the first answer saved and
    # refused (Idempotent).
    def replay_answer(claim) = rows.batch_again(params[:table_id], claim.batch)
end

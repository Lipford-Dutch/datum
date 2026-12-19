# Many cells of a table at once (a paste, or clearing a selection), through
# Rows::Batch: one transaction per row, and each refused value reported with
# its row and field while the good ones save.
class Pages::CellsController < ApplicationController
  include PageAccess

  def update
    table = find_table(:edit, params[:page_id])
    given = params.to_unsafe_h
    undo = {}
    result = Rows::Batch.new(Current.member, table).call(rows: given["rows"], add: given["add"], undo: undo)
    if result.ok?
      fields = table.fields.to_a
      render json: { rows: Rows::Json.rows(result.rows, fields, access: access), added: Rows::Json.rows(result.added, fields, access: access),
                     undo: undo, refused: result.refused, saved: result.saved }
    else
      render json: { errors: result.problems }, status: :unprocessable_entity
    end
  rescue Rows::Batch::ReplayError => error
    render json: { errors: error.result.problems }, status: error.result.conflict ? :conflict : :unprocessable_entity
  end
end

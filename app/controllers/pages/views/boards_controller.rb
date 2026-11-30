# A board's JSON (board_controller.js): its columns with counts and the
# first page of cards in each shown, open column; or, with column=, the next
# page of one column from offset. Cards move through the endpoints the grid
# writes with (PATCH /pages/:row/values and /pages/:row/move), so a move goes
# through Rows::Write like any edit.
class Pages::Views::BoardsController < ApplicationController
  include PageAccess

  def show
    table = find_table(:view, params[:page_id])
    view = table.views.find(params[:view_id])
    raise ActiveRecord::RecordNotFound unless view.board?

    board = Views::Board.new(view, Current.member)
    fields = table.fields.to_a
    if params[:column].present?
      render json: { column: column_json(board, params[:column], fields, offset: params.fetch(:offset, 0), limit: params.fetch(:limit, Views::Board::PAGE)) }
    else
      columns = board.columns.map { it.to_h.merge(rows: (column_rows(board, it.id, fields) if !it.hidden && !it.collapsed)).compact }
      render json: { view: view, fields: fields, field: board.field&.key, columns: columns }
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end

  private
    def column_json(board, column, fields, offset:, limit:)
      result = board.cards(column, offset: offset, limit: limit)
      { id: column, count: result.total, rows: Rows::Json.rows(result.rows, fields) }
    end

    def column_rows(board, column, fields) = Rows::Json.rows(board.cards(column).rows, fields)
end

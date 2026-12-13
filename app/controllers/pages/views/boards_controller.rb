# A board's JSON (board_controller.js): its columns with counts and the
# first page of cards in each shown, open column; or, with column=, the next
# page of one column from offset. Cards move through the endpoints the grid
# writes with (PATCH /pages/:row/values and /pages/:row/move), so a move goes
# through Rows::Write like any edit. Values, fields and the view leave
# through Computed::Shown and Rows::Json (M6's one way out): a value from a
# table the member may not view is only a count, and a board whose view
# filters or sorts by such a field answers the rule's sentence (422) in
# place of columns and counts.
class Pages::Views::BoardsController < ApplicationController
  include PageAccess
  include QueryParams

  def show
    table = find_table(:view, params[:page_id])
    view = table.views.find(params[:view_id])
    raise ActiveRecord::RecordNotFound unless view.board?

    board = Views::Board.new(view, Current.member, **view_query_overrides(view))
    fields = table.fields.to_a
    if params[:column].present?
      render json: { column: column_json(board, params[:column], fields, offset: params.fetch(:offset, 0), limit: params.fetch(:limit, Views::Board::PAGE)) }
    else
      columns = board.columns.map { it.to_h.merge(rows: (column_rows(board, it.id, fields) if !it.hidden && !it.collapsed)).compact }
      shown = Computed::Shown.new(access)
      render json: { view: shown.view(view), fields: shown.fields(fields), field: board.field&.key, columns: columns }
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end

  private
    def column_json(board, column, fields, offset:, limit:)
      result = board.cards(column, offset: offset, limit: limit)
      { id: column, count: result.total, rows: Rows::Json.rows(result.rows, fields, access: access) }
    end

    def column_rows(board, column, fields) = Rows::Json.rows(board.cards(column).rows, fields, access: access)
end

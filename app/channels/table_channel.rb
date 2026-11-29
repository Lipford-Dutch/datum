# One stream per table: every change to its rows and fields, as a small JSON
# signal ({ event, row, changed, by }) sent by Rows::Write and Fields::Shape.
# Only a member who may view the table can subscribe; the grid (M5) listens.
class TableChannel < ApplicationCable::Channel
  def subscribed
    table = Page.find_by(id: params[:table_id])
    if table&.table? && Access.new(current_member).allow?(:view, table)
      stream_from Rows::Write.stream(table)
    else
      reject
    end
  end
end

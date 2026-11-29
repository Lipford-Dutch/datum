# Clearing a selection of a view's grid: { view, ranges: [[first, last]],
# fields: [keys] }. Up to Rows::Clear::INLINE rows at once, answering how
# many values were cleared; more in ClearCellsJob, answering 202 with the
# job's token and the number of rows, its progress then on the table's stream.
class Pages::ClearsController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    clear = Rows::Clear.new(Current.member, table.views.find(params[:view]))
    ranges = plain(params[:ranges])
    ids = clear.ids(ranges)
    keys = Array(plain(params[:fields])).map(&:to_s)
    if ids.size > Rows::Clear::INLINE
      token = SecureRandom.hex(8)
      ClearCellsJob.perform_later(Current.member, clear.view, ranges, keys, token)
      render json: { job: token, rows: ids.size }, status: :accepted
    else
      render json: { cleared: clear.call(ids, keys), rows: ids.size }
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end
end

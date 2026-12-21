# A view's rows, in its filters and sorts, with its totals when asked (Api::Views#rows).
class Api::V1::Views::RowsController < Api::V1::BaseController
  def index = render_data(Api::Views.new(current_agent).rows(params[:view_id], query.hash))
end

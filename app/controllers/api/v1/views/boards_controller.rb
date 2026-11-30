# A board's columns with their counts and first cards (Api::Views#board).
class Api::V1::Views::BoardsController < Api::V1::BaseController
  def show = render_data(Api::Views.new(current_agent).board(params[:view_id]))
end

# Where a background task has got (Api::Tasks).
class Api::V1::TasksController < Api::V1::BaseController
  def show = render_data(Api::Tasks.new(current_agent).read(params[:id]))
end

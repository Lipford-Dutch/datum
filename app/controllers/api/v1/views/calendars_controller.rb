# A calendar's rows in a range of days (Api::Views#calendar).
class Api::V1::Views::CalendarsController < Api::V1::BaseController
  def show = render_data(Api::Views.new(current_agent).calendar(params[:view_id], query.hash.except("view_id")))
end

# A table with its fields and views (Api::Tables).
class Api::V1::TablesController < Api::V1::BaseController
  def show = render_data(Api::Tables.new(current_agent).read(params[:id]))
end

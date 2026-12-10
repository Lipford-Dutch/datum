# Pull event feed (Api::Events): GET /api/v1/events?after=
class Api::V1::EventsController < Api::V1::BaseController
  def index = render_data(Api::Events.new(current_agent).list(query.hash))
end

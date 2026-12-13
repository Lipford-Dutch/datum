# GET /api/v1/members — active workspace members (no emails).
class Api::V1::MembersController < Api::V1::BaseController
  def index = render_data(Api::Members.new(current_agent).list(query.hash))
end

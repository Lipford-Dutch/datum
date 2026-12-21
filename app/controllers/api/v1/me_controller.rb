# GET /api/v1/me — the token's member, and the person an agent works for.
class Api::V1::MeController < Api::V1::BaseController
  def show = render_data(Api::Me.new(current_agent).read)
end

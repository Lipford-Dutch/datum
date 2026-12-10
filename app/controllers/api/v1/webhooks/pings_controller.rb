# POST /api/v1/webhooks/:id/ping — send a signed test event to a webhook.
class Api::V1::Webhooks::PingsController < Api::V1::BaseController
  skip_around_action :idempotently

  def create
    body.only!(%w[])
    render_data(Api::Webhooks.new(current_agent).ping(params[:webhook_id]))
  end

  private
    def body_required? = false
end

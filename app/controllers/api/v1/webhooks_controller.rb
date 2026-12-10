# Webhooks management (Api::Webhooks).
class Api::V1::WebhooksController < Api::V1::BaseController
  def index = render_data(webhooks.list(query.hash))
  def show = render_data(webhooks.read(params[:id]))
  def create = render_data(webhooks.create(body), status: :created)
  def update = render_data(webhooks.update(params[:id], body))
  def destroy = render_data(webhooks.delete(params[:id]))

  private
    def webhooks = Api::Webhooks.new(current_agent)

    def replay(ids, many:) = webhooks.read(ids.first)
end

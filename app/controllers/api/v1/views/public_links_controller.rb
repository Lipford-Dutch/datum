# A view's public link (#103, Api::Views): switched on, it answers the link
# once (only its digest is kept); switched off, the link opens nothing. A
# form has its own (FormLinksController).
class Api::V1::Views::PublicLinksController < Api::V1::BaseController
  # Each POST makes a new link and the token is never kept, so a repeat
  # cannot answer the first again: it makes another.
  skip_around_action :idempotently
  def create
    link = Api::Views.new(current_agent).switch_on_public_link(params[:view_id])
    render_data({ "data" => { "id" => link.view_id, "public_link" => true, "url" => public_view_url(link.view_id, token: link.token) } }, status: :created)
  end

  def destroy = render_data(Api::Views.new(current_agent).switch_off_public_link(params[:view_id]))

  private
    def body_required? = false
end

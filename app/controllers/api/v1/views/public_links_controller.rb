# A view's public link (#103, Api::Views): switched on, it answers the link
# once (only its digest is kept); switched off, the link opens nothing. A
# form has its own (FormLinksController).
class Api::V1::Views::PublicLinksController < Api::V1::BaseController
  # Each POST makes a new link and the token is never kept, so a repeat
  # cannot answer the first again: it makes another.
  skip_around_action :idempotently
  # restore: true switches the link datum switched off back on, at the same
  # address: the answer has no url, since the token was shown once.
  def create
    restore = body.only!(%w[restore]).boolean("restore") || false
    link = Api::Views.new(current_agent).switch_on_public_link(params[:view_id], restore: restore)
    data = { "id" => link.view_id, "public_link" => true }
    data = restore ? data.merge("restored" => true) : data.merge("url" => public_view_url(link.view_id, token: link.token))
    render_data({ "data" => data }, status: :created)
  end

  def destroy = render_data(Api::Views.new(current_agent).switch_off_public_link(params[:view_id]))

  private
    def body_required? = false
end

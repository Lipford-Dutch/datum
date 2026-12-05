# A form's public link (Api::Views): switched on, it answers the link once
# (only its digest is kept); switched off, the link opens nothing.
class Api::V1::Views::FormLinksController < Api::V1::BaseController
  # Each POST makes a new link and the token is never kept, so a repeat
  # cannot answer the first again: it makes another.
  skip_around_action :idempotently
  def create
    token = Api::Views.new(current_agent).switch_on_form_link(params[:view_id])
    render_data({ "data" => { "id" => params[:view_id].to_i, "form_link" => true, "url" => public_form_url(token: token) } }, status: :created)
  end

  def destroy = render_data(Api::Views.new(current_agent).switch_off_form_link(params[:view_id]))

  private
    def body_required? = false
end

# PUT /api/v1/pages/:id/body — replaces a page's body with Markdown or sanitized HTML.
class Api::V1::Pages::BodiesController < Api::V1::BaseController
  def update
    version = request.headers["If-Match"]&.delete_prefix("W/")&.delete_prefix('"')&.delete_suffix('"')&.presence
    render_data(Api::Pages.new(current_agent).update_body(params[:id], body, version: version))
  end
end

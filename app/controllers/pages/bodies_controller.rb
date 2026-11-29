# Saving a page's body on its own, from the version the editor started with.
# Autosave sends JSON: 200 with the new version, 409 when someone else saved
# first (the member chooses whose text to keep), 422 with a sentence.
class Pages::BodiesController < ApplicationController
  include PageAccess

  def update
    page = find_page(:edit, params[:page_id])
    attributes = params.expect(page: %i[ body body_version ])
    if page.update_body(attributes[:body], version: attributes[:body_version])
      respond_to do |format|
        format.html { redirect_to page }
        format.json { render json: { version: page.body_version } }
      end
    else
      refuse page, page.errors.full_messages.to_sentence, :unprocessable_entity
    end
  rescue Page::Body::Stale => stale
    refuse page, "#{stale.message}.", :conflict, version: stale.current_version
  end

  private
    def refuse(page, message, status, **details)
      respond_to do |format|
        format.html { redirect_to page, alert: message }
        format.json { render json: { error: message, **details }, status: status }
      end
    end
end

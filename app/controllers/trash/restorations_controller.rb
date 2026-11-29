# Restoring a page from the trash, with everything under it.
class Trash::RestorationsController < ApplicationController
  include PageAccess

  def create
    page = find_page(:edit, params[:page_id], trashed: true)
    page.restore
    redirect_to page, notice: "#{page.name} is restored."
  end
end

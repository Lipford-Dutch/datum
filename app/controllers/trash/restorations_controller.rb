# Restoring a page from the trash, with everything under it.
class Trash::RestorationsController < ApplicationController
  include PageAccess

  def create
    page = find_page(:edit, params[:page_id], trashed: true)
    if page.row?
      result = Rows::Write.new(Current.member).restore(page)
      return redirect_to(trash_path, alert: result.problems.to_sentence) unless result.ok?
    else
      page.restore
    end
    redirect_to page, notice: "#{page.name} is restored."
  end
end

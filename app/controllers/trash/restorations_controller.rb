# Restoring a page from the trash, with everything under it. JSON (the undo
# after deleting a row) answers 204, or 422 with a sentence.
class Trash::RestorationsController < ApplicationController
  include PageAccess

  def create
    page = find_page(:edit, params[:page_id], trashed: true)
    if page.row?
      result = Rows::Write.new(Current.member).restore(page)
      return refuse(result.problems) unless result.ok?
    else
      page.restore
    end
    respond_to do |format|
      format.html { redirect_to page, notice: "#{page.name} is restored." }
      format.json { head :no_content }
    end
  end

  private
    def refuse(problems)
      respond_to do |format|
        format.html { redirect_to trash_path, alert: problems.to_sentence }
        format.json { render json: { errors: problems }, status: :unprocessable_entity }
      end
    end
end

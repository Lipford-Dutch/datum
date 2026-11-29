# Deleting one page in the trash for good, with everything under it.
class Trash::PagesController < ApplicationController
  include PageAccess

  def destroy
    page = find_page(:edit, params[:id], trashed: true)
    page.destroy_for_good
    redirect_to trash_path, notice: "#{page.name} is deleted for good."
  end
end

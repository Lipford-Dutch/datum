# The trash: pages deleted in the last 30 days that the member could edit.
# Owners can empty it.
class TrashesController < ApplicationController
  include PageAccess

  require_role :owner, only: :destroy

  def show
    @pages = access.trashed.includes(:parent).order(trashed_at: :desc).to_a
  end

  def destroy
    failed = Page.destroy_each_for_good(access.trashed.to_a)
    if failed.zero?
      redirect_to trash_path, notice: "The trash is empty."
    else
      redirect_to trash_path, alert: "#{failed} #{"page".pluralize(failed)} could not be deleted and #{failed == 1 ? "is" : "are"} still in the trash. Everything else was deleted."
    end
  end
end

# The trash: pages deleted in the last 30 days that the member could edit.
# Owners can empty it.
class TrashesController < ApplicationController
  include PageAccess

  require_role :owner, only: :destroy

  def show
    @pages = access.trashed.includes(:parent).order(trashed_at: :desc).to_a
  end

  def destroy
    access.trashed.to_a.each(&:destroy_for_good)
    redirect_to trash_path, notice: "The trash is empty."
  end
end

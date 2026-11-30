# The trash: pages deleted in the last 30 days that the member could edit.
# Owners and editors can empty it (#54): an owner's empty removes
# everything, an editor's what they could delete one by one (Page.empty_trash).
class TrashesController < ApplicationController
  include PageAccess

  require_role :editor, only: :destroy

  def show
    @pages = access.trashed.includes(:parent).order(trashed_at: :desc).to_a
  end

  def destroy
    emptied = Page.empty_trash(access)
    if emptied.failed.positive?
      redirect_to trash_path, alert: "#{emptied.failed} #{"page".pluralize(emptied.failed)} could not be deleted and #{emptied.failed == 1 ? "is" : "are"} still in the trash. Everything else was deleted."
    elsif emptied.kept.positive?
      redirect_to trash_path, notice: "Deleted what you could. #{emptied.kept} #{"page".pluralize(emptied.kept)} #{emptied.kept == 1 ? "holds" : "hold"} pages you cannot change, and #{emptied.kept == 1 ? "stays" : "stay"} for an owner."
    else
      redirect_to trash_path, notice: "The trash is empty."
    end
  end
end

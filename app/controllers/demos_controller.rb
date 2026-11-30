# The sample workspace (Demo), owners only: adding it, from the home page of
# a workspace with no pages yet; and removing it (Demo::Removal), from a
# screen that names first what will go and what members added, with a tick
# for each kind of their work that would be deleted with it.
class DemosController < ApplicationController
  require_role :owner

  def show
    return redirect_to(root_path, notice: "There is no sample workspace to remove.") unless Demo.present?

    @plan = removal.plan
  end

  def create
    welcome = Demo.new(Current.member).build
    redirect_to page_path(welcome), notice: "The sample workspace is ready. Look around, change anything, and remove it when you are done."
  rescue Demo::Refused => refused
    redirect_to root_path, alert: refused.message
  end

  def destroy
    result = removal.remove(rows: params[:rows] == "1", links: params[:links] == "1")
    if result.ok?
      redirect_to root_path, notice: "The sample workspace is deleted. What you added is kept, unless you ticked it."
    else
      redirect_to demo_path, alert: result.problems.to_sentence
    end
  end

  private
    def removal = Demo::Removal.new(Current.member)
end

# The sample workspace (Demo), owners only: adding it, from the home page of
# a workspace with no pages yet, and removing it in one step.
class DemosController < ApplicationController
  require_role :owner

  def create
    welcome = Demo.new(Current.member).build
    redirect_to page_path(welcome), notice: "The sample workspace is ready. Look around, change anything, and remove it when you are done."
  rescue Demo::Refused => refused
    redirect_to root_path, alert: refused.message
  end

  def destroy
    Demo.new(Current.member).remove
    redirect_to root_path, notice: "The sample workspace is deleted, with everything in it."
  end
end

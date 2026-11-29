# One branch of the sidebar tree, loaded when it is first expanded, so a
# workspace with thousands of pages loads only what is open. Without a page
# id it is the top of the sidebar: the top level and its controls.
class Pages::ChildrenController < ApplicationController
  include PageAccess

  def index
    if params[:page_id]
      @parent = find_page(:view, params[:page_id])
      render :branch, layout: false
    else
      render :tree, layout: false
    end
  end
end

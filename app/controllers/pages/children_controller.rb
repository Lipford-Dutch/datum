# One branch of the sidebar tree, BRANCH_SIZE children at a time, loaded when
# it is first expanded (and again when a live update says it changed), so a
# workspace with thousands of pages loads only what is open. Without a page id
# it is the top level.
class Pages::ChildrenController < ApplicationController
  include PageAccess

  def index
    @parent = find_parent(:view, params[:page_id])
    @batch = [ params[:batch].to_i, 1 ].max
    render :branch, layout: false
  end
end

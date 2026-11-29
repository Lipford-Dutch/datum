# Moving a page: into another page or the top level, before a sibling, first
# or last. Drag in the sidebar sends JSON; the "Move to" dialog posts a form.
class Pages::MovesController < ApplicationController
  include PageAccess

  before_action :set_page

  # The dialog browses one branch at a time (BRANCH_SIZE pages per batch),
  # starting from the page's own parent, so it never loads the whole workspace.
  def edit
    @within = find_parent(:view, params.key?(:within) ? params[:within] : @page.parent_id)
    @batch = [ params[:batch].to_i, 1 ].max
    @pages = access.children_of(@within).where.not(id: @page.id)
      .offset((@batch - 1) * Page::BRANCH_SIZE).limit(Page::BRANCH_SIZE + 1).to_a
    @can_move_here = @within != @page && access.allow?(:edit, @within)
    siblings = access.children_of(@page.parent)
    @previous = siblings.where("(position, id) < (?, ?)", @page.position, @page.id).reorder(position: :desc, id: :desc).first
    @later = siblings.where("(position, id) > (?, ?)", @page.position, @page.id).limit(2).to_a
    render layout: false
  end

  def update
    parent = find_parent(:edit, params[:parent_id])
    @page.move_to(parent: parent, before: before_in(parent))
    respond_to do |format|
      format.html { redirect_to @page, notice: "#{@page.name} is moved." }
      format.json { head :no_content }
    end
  rescue Page::Tree::InvalidMove => error
    respond_to do |format|
      format.html { redirect_to @page, alert: error.message }
      format.json { render json: { error: error.message }, status: :unprocessable_entity }
    end
  end

  private
    def set_page
      @page = find_page(:edit, params[:page_id])
    end

    # The sibling to land before: one the member can see among parent's
    # children, never just any id from the request. "first" lands first.
    def before_in(parent)
      siblings = access.children_of(parent).where.not(id: @page.id)
      params[:before_id] == "first" ? siblings.first : siblings.find_by(id: params[:before_id])
    end
end

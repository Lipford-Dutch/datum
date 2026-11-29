# Moving a page: into another page or the top level, before a sibling or
# last. Drag in the sidebar sends JSON; the "Move to" dialog posts a form.
class Pages::MovesController < ApplicationController
  include PageAccess

  before_action :set_page

  def edit
    @outline = Page::Outline.new(access.visible.select(:id, :parent_id, :title, :position)).without(@page)
    @siblings = access.children_of(@page.parent).pluck(:id)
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

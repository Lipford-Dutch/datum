# Moving a page: into another page or the top level, before a sibling, first
# or last. Drag in the sidebar sends JSON; the "Move to" dialog posts a form.
class Pages::MovesController < ApplicationController
  include PageAccess

  before_action :set_page

  # The dialog browses one branch at a time (BRANCH_SIZE pages per batch),
  # starting from the page's own parent, so it never loads the whole workspace.
  def edit
    raise ActiveRecord::RecordNotFound if @page.row? # a row moves within its table, by position

    # By default, the nearest page above it the member may see, or the top level.
    @within = params.key?(:within) ? find_parent(:view, params[:within]) : access.visible_ancestors(@page).last
    @batch = batch_param(Page::BRANCH_SIZE)
    @pages = access.children_of(@within).where.not(id: @page.id)
      .offset((@batch - 1) * Page::BRANCH_SIZE).limit(Page::BRANCH_SIZE + 1).to_a
    @can_move_here = @within != @page && (@within.nil? || @within.page?) && access.allow?(:edit, @within)
    @sharing_notice = @can_move_here ? Sharing.move_notice(@page, @within) : []
    @links_notice = Sharing.move_links_notice(@page, @within) if @can_move_here
    siblings = access.children_of(@page.parent)
    @previous = siblings.where("(position, id) < (?, ?)", @page.position, @page.id).reorder(position: :desc, id: :desc).first
    @later = siblings.where("(position, id) > (?, ?)", @page.position, @page.id).limit(2).to_a
    render layout: false
  end

  def update
    return move_row if @page.row?

    parent = find_parent(:edit, params[:parent_id])
    @page.move_to(parent: parent, before: before_in(parent), sharing_confirmed: params[:sharing_confirmed].present?,
      switch_off_links: params[:switch_off_links].present?)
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
    # A row moves just before another row of its table (before_id; none means last).
    # A refused move (its before row is in the trash) answers 422 with a sentence.
    def move_row
      given = params[:before_id]
      before = Page.rows.find_by(id: given.to_s, parent_id: @page.parent_id) if (given.is_a?(String) || given.is_a?(Integer)) && given.present?
      result = Rows::Write.new(Current.member).move(@page, before: before)
      respond_to do |format|
        format.html { redirect_to @page, (result.ok? ? :notice : :alert) => (result.ok? ? "#{@page.name} is moved." : result.problems.to_sentence) }
        format.json { result.ok? ? head(:no_content) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
      end
    end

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

# A page: showing it, adding one, saving its title or body, and moving it
# to the trash.
class PagesController < ApplicationController
  include PageAccess

  def show
    @page = find_page(:view, params[:id])
    @editable = access.allow?(:edit, @page)
  end

  def create
    parent = find_parent(:edit, params[:parent_id])
    page = Page.add(parent: parent, created_by: Current.member)
    redirect_to page
  end

  # The title saves on its own, without a reload (autosave sends JSON); a
  # plain form post gets a redirect. The body saves through Pages::BodiesController.
  def update
    @page = find_page(:edit, params[:id])
    if @page.update(params.expect(page: [ :title ]))
      respond_to do |format|
        format.html { redirect_to @page }
        format.json { head :no_content }
      end
    else
      respond_to do |format|
        format.html { redirect_to @page, alert: @page.errors.full_messages.to_sentence }
        format.json { render json: { error: @page.errors.full_messages.to_sentence }, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    page = find_page(:edit, params[:id])
    page.trash
    back_to = page.parent && access.allow?(:view, page.parent) ? page_path(page.parent) : root_path
    redirect_to back_to, notice: "#{page.name} is in the trash."
  end
end

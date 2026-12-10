# A page: showing it, adding one, saving its title or body, and moving it
# to the trash. A table shows its first view's grid (TablePage); a row
# shows its values. A row's title is its primary field, so it saves, and the
# row goes to the trash, through Rows::Write.
class PagesController < ApplicationController
  include PageAccess
  include TablePage
  include HtmlOnly

  html_only only: :show

  def show
    @page = find_page(:view, params[:id])
    @editable = access.allow?(:edit, @page)
    return show_table(@page, @page.default_view) if @page.table?

    render "rows/show" if @page.row?
  end

  def create
    parent = find_parent(:edit, params[:parent_id])
    page = Page.add(parent: parent, created_by: Current.member)
    redirect_to page
  rescue Page::Tree::InvalidMove => error
    redirect_to parent ? page_path(parent) : root_path, alert: "#{error.message}."
  end

  # The title saves on its own, without a reload (autosave sends JSON); a
  # plain form post gets a redirect. The body saves through Pages::BodiesController.
  def update
    @page = find_page(:edit, params[:id])
    return update_row_title if @page.row?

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
    page.row? ? Rows::Write.new(Current.member).trash(page) : page.trash
    back_to = page.parent && access.allow?(:view, page.parent) ? page_path(page.parent) : root_path
    respond_to do |format|
      format.html { redirect_to back_to, flash: { notice: "#{page.name} is in the trash.", undo_trash: page.id } }
      format.json { head :no_content }
    end
  rescue Page::Trash::Locked => locked
    respond_to do |format|
      format.html { redirect_to page, alert: locked.message }
      format.json { render json: { error: locked.message }, status: :unprocessable_entity }
    end
  end

  private
    def update_row_title
      key = @page.table.primary_field.key
      result = Rows::Write.new(Current.member).update(@page, { key => params.expect(page: [ :title ])[:title] })
      respond_to do |format|
        format.html { redirect_to @page, (result.ok? ? :notice : :alert) => result.problems.to_sentence.presence }
        format.json { result.ok? ? head(:no_content) : render(json: { error: result.problems.to_sentence }, status: :unprocessable_entity) }
      end
    end
end

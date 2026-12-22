# A page through a public link: the linked page (no id) or one under it.
# A page lists its child pages; a table its rows, read only, 50 at a time;
# a row its values. Person fields, and any field worked out from one, are left
# out: they would show member names (Computed::Sources#public_fields). A
# view's link opens only its view (Public::ViewsController), never a page.
class Public::PagesController < Public::BaseController
  ROWS_PER_PAGE = 50

  layout "public"
  prepend_view_path Rails.root.join("app/views/public/overrides") # files in a body go through the link

  helper_method :link, :public_path_for
  rescue_from Rows::Query::Invalid, with: :render_not_found
  before_action :html_only, :page_link_only

  def show
    @page = find_page(:view, params[:id] || link&.page_id)
    @batch = batch_param(@page.table? ? ROWS_PER_PAGE : Page::BRANCH_SIZE)
    if @page.table?
      show_table
    elsif @page.row?
      @fields = public_fields(@page.table)
      render :row
    else
      @children = access.children_of(@page).offset((@batch - 1) * Page::BRANCH_SIZE).limit(Page::BRANCH_SIZE + 1).to_a
    end
  end

  private
    def page_link_only
      raise ActiveRecord::RecordNotFound if link&.view_link?
    end

    def show_table
      @fields = public_fields(@page)
      @rows = rows_in_batch(ROWS_PER_PAGE) do |batch|
        Rows::Query.new(@page, member: nil, access: access, offset: (batch - 1) * ROWS_PER_PAGE, limit: ROWS_PER_PAGE).result
      end
      render :table
    end

    def public_fields(table) = Computed::Sources.new(access).public_fields(table)

    # Where page opens through this link.
    def public_path_for(page, **options)
      page.id == link.page_id ? public_link_page_path(token: params[:token], **options) : public_page_path(page, token: params[:token], **options)
    end
end

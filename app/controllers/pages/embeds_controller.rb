# The picker for inserting a view into a page body: the tables the member
# may view (Embeds::PICKER_SIZE at a time, found by name), then one table's
# views. Only a member who may edit the page inserts anything.
class Pages::EmbedsController < ApplicationController
  include PageAccess

  def index
    @page = find_page(:edit, params[:page_id])
    if params[:table].present?
      @table = find_table(:view, params[:table])
      @views = @table.views.to_a
    else
      @filter = params[:filter].to_s.strip
      tables = access.visible.where(kind: "table")
      tables = tables.where("pages.title LIKE ? ESCAPE '\\'", "%#{Page.sanitize_sql_like(@filter)}%") if @filter.present?
      @tables = tables.order(:title, :id).limit(Embeds::PICKER_SIZE + 1).to_a
    end
    render layout: false
  end
end

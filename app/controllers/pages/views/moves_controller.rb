# Reordering a table's views: one place left or right from a form, or just
# before another view (before_id; none means last) from JSON.
class Pages::Views::MovesController < ApplicationController
  include PageAccess

  def update
    table = find_table(:edit, params[:page_id])
    view = table.views.find(params[:view_id])
    Views::Edit.new(Current.member, table).move(view, before: before(table, view))
    respond_to do |format|
      format.html { redirect_to page_view_path(table, view) }
      format.json { head :no_content }
    end
  end

  private
    def before(table, view)
      views = table.views.to_a
      index = views.index(view)
      case params[:direction]
      when "left" then index.zero? ? views[1] : views[index - 1]
      when "right" then views[index + 2]
      else views.find { it.id.to_s == params[:before_id].to_s }
      end
    end
end

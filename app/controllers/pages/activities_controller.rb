# A page's activity panel list: comments and changes, 50 at a time, as a
# Turbo Frame (the first batch, or the next after a cursor).
class Pages::ActivitiesController < ApplicationController
  include PageAccess
  include HtmlOnly

  html_only

  def show
    @page = find_page(:view, params[:page_id])
    @activity = Activity.new(@page, filter: params[:filter], cursor: params[:cursor])
    @cursor = params[:cursor].presence
    render layout: false
  end
end

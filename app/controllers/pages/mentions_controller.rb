# Who may be mentioned on a page: the members who may view it, matching
# what was typed after @, as Lexxy prompt items. At most Mentions::OFFERED.
class Pages::MentionsController < ApplicationController
  include PageAccess

  def index
    @page = find_page(:view, params[:page_id])
    @members = Mentions.offer(@page, params[:filter])
    render layout: false
  end
end

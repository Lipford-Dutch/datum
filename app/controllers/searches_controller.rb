# The search box (M13): GET /search?q= answers the full results page, and
# with frame=1 the few results the header shows as the member types. Search
# filters everything through Access; this only reads the parameters.
class SearchesController < ApplicationController
  include TextParams

  HEADER_LIMIT = 5

  def show
    @query = text_param(:q).to_s.first(200)
    offset = text_param(:offset)
    if text_param(:frame).present?
      @result = Search.new(Current.member).find(@query, limit: HEADER_LIMIT)
      render partial: "searches/header_results", locals: { result: @result }
    else
      @group = text_param(:group).presence_in(Search::GROUPS)
      @result = Search.new(Current.member).find(@query, group: @group, offset: offset, limit: Search::PER_GROUP)
    end
  end
end

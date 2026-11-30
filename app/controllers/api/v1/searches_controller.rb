# Search (Api::Search): 501 until M13 builds it.
class Api::V1::SearchesController < Api::V1::BaseController
  def show = render_data(Api::Search.new(current_agent).call(query.hash))
end

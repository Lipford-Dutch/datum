# Search (Api::Search, M13): the pages and rows the agent may see whose words match.
class Api::V1::SearchesController < Api::V1::BaseController
  def show = render_data(Api::Search.new(current_agent).call(query.hash))
end

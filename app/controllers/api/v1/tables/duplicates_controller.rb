# Duplicating a table (Api::Tables#duplicate, Tables::Duplicate): the copy, and
# with rows the task copying them.
class Api::V1::Tables::DuplicatesController < Api::V1::BaseController
  def create = render_data(Api::Tables.new(current_agent).duplicate(params[:table_id], body), status: :created)

  private
    # An Idempotency-Key repeat: the copy, read again (Idempotent).
    def replay(ids, many:) = Api::Tables.new(current_agent).read(ids.first)
end

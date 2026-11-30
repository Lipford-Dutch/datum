# A table's fields: adding, changing and deleting them through Fields::Shape (Api::Tables).
class Api::V1::FieldsController < Api::V1::BaseController
  def create = render_data(tables.add_field(params[:table_id], body), status: :created)
  def update = render_data(tables.change_field(params[:id], body))
  def destroy = render_data(tables.delete_field(params[:id]))

  private
    def tables = Api::Tables.new(current_agent)

    # An Idempotency-Key repeat: the field added, read again (Idempotent).
    def replay(ids, many:) = tables.read_field(ids.first)
end

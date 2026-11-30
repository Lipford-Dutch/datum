# A table's views (Api::Views): adding one to a table, reading, changing and
# deleting it.
class Api::V1::ViewsController < Api::V1::BaseController
  def create = render_data(views.create(params[:table_id], body), status: :created)
  def show = render_data(views.read(params[:id]))
  def update = render_data(views.update(params[:id], body))
  def destroy = render_data(views.delete(params[:id]))

  private
    def views = Api::Views.new(current_agent)

    # An Idempotency-Key repeat: the view added, read again (Idempotent).
    def replay(ids, many:) = views.read(ids.first)
end

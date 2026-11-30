# Pages: the tree, one page with its body, adding, renaming, moving, trash (Api::Pages).
class Api::V1::PagesController < Api::V1::BaseController
  def index = render_data(pages.list(query.hash))
  def show = render_data(pages.read(params[:id]))
  def create = render_data(pages.create(body), status: :created)
  def update = render_data(pages.update(params[:id], body))
  def destroy = render_data(pages.trash(params[:id]))

  private
    def pages = Api::Pages.new(current_agent)

    # An Idempotency-Key repeat: the page made, read again (Idempotent).
    def replay(ids, many:) = pages.read(ids.first)
end

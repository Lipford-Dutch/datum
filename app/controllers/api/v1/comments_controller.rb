# Comments on a page, row or table (Api::Comments).
class Api::V1::CommentsController < Api::V1::BaseController
  def index = render_data(comments.list(params[:page_id], query.hash))
  def create = render_data(comments.create(params[:page_id], body), status: :created)

  private
    def comments = Api::Comments.new(current_agent)

    # An Idempotency-Key repeat: the comment added, read again (Idempotent).
    def replay(ids, many:) = comments.read(ids.first)
end

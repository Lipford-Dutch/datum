# A table's rows: listing, reading, adding, changing and trashing (Api::Rows).
# A row's version is its ETag; If-Match with it makes a later edit a 409.
class Api::V1::RowsController < Api::V1::BaseController
  def index = render_data(rows.list(params[:table_id], query.hash))
  def create = render_data(rows.create(params[:table_id], body), status: :created)
  def destroy = render_data(rows.trash(params[:id]))

  def show
    answer = rows.read(params[:id])
    response.headers["ETag"] = %("#{answer.dig("data", "version")}")
    render_data(answer)
  end

  def update
    answer = rows.update(params[:id], body, version: if_match)
    response.headers["ETag"] = %("#{answer.dig("data", "version")}")
    render_data(answer)
  end

  private
    def rows = Api::Rows.new(current_agent)

    # An Idempotency-Key repeat: the rows added, read again (Idempotent).
    def replay(ids, many:) = many ? rows.read_many(ids) : rows.read(ids.first)

    # The version in If-Match, quoted or not ("*" means any version).
    def if_match
      given = request.headers["If-Match"].to_s.strip.delete_prefix("W/").delete('"')
      given.presence unless given == "*"
    end
end

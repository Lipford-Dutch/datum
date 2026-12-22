# A view as a CSV file (Export::View), for any member who may view its table,
# as they have it privately (#102: QueryParams#private_view). Streamed: the
# file's lines go out a block of rows at a time.
class Pages::Views::ExportsController < ApplicationController
  include PageAccess
  include QueryParams

  def show
    table = find_table(:view, params[:page_id])
    export = Export::View.new(Current.member, private_view(table.views.find(params[:view_id])))
    headers["Content-Type"] = "text/csv; charset=utf-8"
    headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: export.filename)
    headers["Cache-Control"] = "no-store"
    headers["X-Content-Type-Options"] = "nosniff"
    self.response_body = Enumerator.new { |lines| export.each { lines << it } }
  rescue Rows::Query::Invalid => invalid
    render plain: invalid.problems.join(" "), status: :unprocessable_entity
  end
end

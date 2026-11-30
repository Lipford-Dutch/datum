# A view as a CSV file (Api::Views#export), streamed a block of rows at a
# time, as the web's export is.
class Api::V1::Views::ExportsController < Api::V1::BaseController
  def show
    export = Api::Views.new(current_agent).export(params[:view_id])
    headers["Content-Type"] = "text/csv; charset=utf-8"
    headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: export.filename)
    headers["Cache-Control"] = "no-store"
    headers["Datum-Api-Version"] = Api::VERSION.to_s
    self.response_body = Enumerator.new { |lines| export.each { lines << it } }
  rescue Rows::Query::Invalid => invalid
    render_error(Api::Error.invalid(invalid.problems))
  end
end

# An import's report: each value that was not imported, by line and field,
# with why, as CSV.
class Imports::ReportsController < Imports::BaseController
  def show
    import = find_import(params[:import_id])
    send_data import.report_csv, type: "text/csv; charset=utf-8",
      filename: "#{File.basename(import.filename, ".*")} - import report.csv"
  end
end

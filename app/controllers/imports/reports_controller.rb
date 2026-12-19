# An import's report: each value that was not imported, by line and field,
# with why, as CSV.
class Imports::ReportsController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found

  def show
    import = Import.find_by!(id: params[:import_id], member: Current.member)
    import.check_destination!
    send_data import.report_csv, type: "text/csv; charset=utf-8",
      filename: "#{File.basename(import.filename, ".*")} - import report.csv"
  end
end

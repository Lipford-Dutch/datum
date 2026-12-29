# Starting an import: any new table and its fields are made and the rows are
# added in the background. Starting one already started (twice at once, or
# after it finished) changes nothing and shows where it is.
class Imports::StartsController < Imports::BaseController
  def create
    import = find_import(params[:import_id])
    import.start!
    redirect_to import
  rescue Import::Refused => refused
    redirect_to import, alert: refused.message
  end
end

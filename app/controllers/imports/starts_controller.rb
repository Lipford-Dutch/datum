# Starting an import: any new table and its fields are made and the rows are
# added in the background. Starting one already started (twice at once, or
# after it finished) changes nothing and shows where it is.
class Imports::StartsController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found

  def create
    import = Import.find_by!(id: params[:import_id], member: Current.member)
    import.check_destination!
    import.start!
    redirect_to import
  rescue Import::Refused => refused
    redirect_to import, alert: refused.message
  end
end

# Cancelling an import that is running: its task stops and removes the table.
class Imports::CancellationsController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found

  def create
    import = Import.find_by!(id: params[:import_id], member: Current.member)
    import.cancel!
    redirect_to import
  end
end

# Cancelling an import that is running: its task stops and removes only a table it created.
class Imports::CancellationsController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found

  def create
    import = Import.find_by!(id: params[:import_id], member: Current.member)
    import.check_destination!
    import.cancel!
    redirect_to import
  end
end

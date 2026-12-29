# Cancelling an import that is running: its task stops and removes only a table it created.
class Imports::CancellationsController < Imports::BaseController
  def create
    import = find_import(params[:import_id])
    import.cancel!
    redirect_to import
  end
end

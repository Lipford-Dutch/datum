# A table's background task (BulkTask), for the grid that started it: where
# it has got. A task lost with its process (stale) is started again from
# where it was by asking.
class Pages::TasksController < ApplicationController
  include PageAccess

  def show
    table = find_table(:view, params[:page_id])
    task = table.bulk_tasks.progress.find(params[:id]).picked_up
    render json: { task: task }
  end
end

# Going on with a task that stopped: the rest of what it was asked to do, the
# same rows as before, as an editor of the table.
class Pages::Tasks::ResumptionsController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    task = table.bulk_tasks.find(params[:task_id])
    return render(json: { errors: [ "This task is not stopped." ] }, status: :unprocessable_entity) unless task.state == "stopped"

    task.update!(member: Current.member)
    task.enqueue
    render json: { task: task }, status: :accepted
  end
end

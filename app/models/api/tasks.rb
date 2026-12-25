# A background task (BulkTask) through the API: where it has got, for anyone
# who may view its table now, whoever started it. It is read as the grid
# reads it (Pages::TasksController), so one that was lost starts again.
class Api::Tasks < Api::Base
  NOT_FOUND = "There is no such task, or you do not have access to it.".freeze

  def read(id)
    task = BulkTask.progress.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
    raise Api::Error.not_found(NOT_FOUND) unless task&.table && access.allow?(:view, task.table)

    { "data" => json.task(task.picked_up) }
  end
end

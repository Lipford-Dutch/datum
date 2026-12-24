# Clearing a selection of a view's grid: the selected rows (Rows::Selection:
# the loaded ones by id, the rest by place), in the selected fields, through
# Rows::Write#clear. The rows are the ones selected when the member
# confirmed: their ids are captured then. Up to INLINE rows are cleared in
# the request; more in a BulkTask of kind "clear", whose chunks this class
# does (clearing twice is harmless).
class Rows::Clear
  INLINE = 500

  # Clears keys in the rows named by ids now, or in a BulkTask when there are
  # more than INLINE. Answers the number of values cleared, or the task.
  def self.start(member, table, ids, keys, undo: nil)
    keys = Array(keys).map(&:to_s)
    return Rows::Write.new(member).clear(table, ids, keys, undo: undo) if ids.size <= INLINE

    BulkTask.start(kind: "clear", table: table, member: member, items: ids, options: { "keys" => keys })
  end

  def self.stopped_message(task, reason)
    why = reason == :denied ? " because you can no longer change this table" : ""
    "Clearing stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows#{why}. The rest were not changed."
  end

  def initialize(task)
    @task = task
  end

  # One chunk: the values cleared.
  # The member is read again for each chunk: they may have lost their role since.
  def call(ids)
    Rows::Write.new(@task.member.reload).clear(@task.table, ids, @task.options.fetch("keys"))
  end
end

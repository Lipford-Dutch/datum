# Moving selected rows of a table to the trash through Rows::Write#bulk_trash.
# Up to INLINE rows run synchronously in the request; larger selections run in
# a BulkTask of kind "bulk_trash" (trashing an already-trashed row is a no-op).
class Rows::BulkTrash
  INLINE = 500

  def self.start(member, table, ids)
    return Rows::Write.new(member).bulk_trash(table, ids) if ids.size <= INLINE

    raise Access::Denied, "#{member&.name || "Nobody"} may not change #{table.name}" unless Access.new(member).allow?(:edit, table)

    BulkTask.start(kind: "bulk_trash", table: table, member: member, items: ids)
  end

  def self.stopped_message(task, reason)
    why = reason == :denied ? " because you can no longer change this table" : ""
    "Moving rows to trash stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows#{why}. The rest were not changed."
  end

  def initialize(task)
    @task = task
  end

  # The member is read again for each chunk: they may have lost their role since.
  def call(ids)
    Rows::Write.new(@task.member.reload).bulk_trash(@task.table, ids).size
  end
end

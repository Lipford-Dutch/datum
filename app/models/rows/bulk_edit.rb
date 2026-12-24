# Bulk-editing one editable field across selected rows of a table through
# Rows::Write#bulk_update. Up to INLINE rows run synchronously in the request;
# larger selections run in a BulkTask of kind "bulk_edit" (re-running a chunk
# is idempotent).
class Rows::BulkEdit
  INLINE = 500

  def self.start(member, table, ids, field_key, value, undo: nil)
    writer = Rows::Write.new(member)
    return writer.bulk_update(table, ids, field_key, value, undo: undo) if ids.size <= INLINE

    # Validate access and the field/value before queuing a background task.
    raise Access::Denied, "#{member&.name || "Nobody"} may not change #{table.name}" unless Access.new(member).allow?(:edit, table)

    field, _, problems = writer.cast_bulk_value(table, field_key, value)
    return Rows::Write::BulkResult.new(changed: 0, problems: problems) if problems.any?

    BulkTask.start(kind: "bulk_edit", table: table, member: member, items: ids,
      options: { "field" => field.key, "value" => value })
  end

  def self.stopped_message(task, reason)
    why = reason == :denied ? " because you can no longer change this table" : ""
    "Bulk edit stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows#{why}. The rest were not changed."
  end

  def initialize(task)
    @task = task
  end

  # The member is read again for each chunk: they may have lost their role since.
  def call(ids)
    result = Rows::Write.new(@task.member.reload).bulk_update(@task.table, ids, @task.options.fetch("field"), @task.options["value"])
    result.changed
  end
end

# The links one write left for later (Rows::Write::LinkChanges): a BulkTask
# of kind "link" holds them as [op, row id] items, with the row and the field
# in its options, and this class makes one chunk of them through
# Rows::Write#update, as { add:, remove: }, so each chunk is checked, logged
# and worked out like any write. Doing a chunk twice changes nothing more.
class Rows::LinkChanges
  def self.stopped_message(task, reason)
    why = reason == :denied ? " because you can no longer change this table" : ""
    "Linking stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} links#{why}. The rest were not changed."
  end

  def initialize(task)
    @task = task
  end

  # One chunk: how many links it changed.
  # The member is read again for each chunk: they may have lost their role since.
  def call(items)
    row = Page.find_by(id: @task.options["row"])
    return 0 unless row

    ops = items.group_by(&:first).transform_values { it.map(&:last) }
    result = Rows::Write.new(@task.member.reload).update(row, { @task.options["key"] => { "remove" => ops["remove"] || [], "add" => ops["add"] || [] } })
    raise Field::Type::Invalid, result.problems.to_sentence unless result.ok?

    items.size
  end
end

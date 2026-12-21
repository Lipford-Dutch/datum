# Working out computed fields again in many rows, in the background: a
# formula changed, a lookup or rollup pointed elsewhere, a field they read
# deleted or retyped, or one write reaching more linked rows than it does at
# once (Rows::Write::Recalc::FANOUT). A BulkTask of kind "recalculate"
# holds the rows (ids, captured when it started) and what to work out
# (options "dirty": field keys, or "all"); this class does one chunk. Doing
# a chunk twice is harmless: it works out the same values. Until a row's
# chunk is done, the grid marks its computed cells as recalculating.
class Rows::Recalculation
  def self.stopped_message(task, _reason)
    "Recalculating stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows. " \
      "The rest show their earlier values."
  end

  # The ids of the rows of table that a task still has to work out.
  def self.pending(table)
    BulkTask.where(table_id: table.id, kind: "recalculate", state: %w[queued running]).flat_map { it.items.drop(it.done) }.to_set
  end

  def initialize(task)
    @task = task
  end

  # One chunk: how many rows changed.
  def call(ids)
    dirty = @task.options["dirty"]
    Rows::Write.new(@task.member).recalculate(@task.table, ids, dirty == "all" ? :all : Array(dirty), events: :table)
  end
end

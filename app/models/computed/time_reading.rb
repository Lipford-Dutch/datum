# The formulas that read the time (TODAY() or NOW()), and working them out
# again: once a day by RecalculateTodayJob, and when an owner changes the
# workspace's time zone (Workspace#change_time_zone), through a BulkTask per
# table so a large table is done in the background like any recalculation.
module Computed::TimeReading
  module_function

  # The tables outside the trash with a formula that reads the time.
  def tables
    ids = Field.where(type: "formula").select { Computed::Formulas.volatile?(it.options["formula"]) }.map(&:table_id).uniq
    Page.where(id: ids, kind: "table", trashed_at: nil).to_a
  end

  # A recalculation task per table, started by member. Answers the tasks.
  def recalculate_all(by:)
    tables.filter_map do |table|
      keys = Computed::Plan.new(table).volatile_keys
      ids = table.live_rows.order(:position, :id).pluck(:id)
      next if keys.empty? || ids.empty?

      BulkTask.start(kind: "recalculate", table: table, member: by, items: ids, options: { "dirty" => keys })
    end
  end
end

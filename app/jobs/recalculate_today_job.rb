# Once a day (config/recurring.yml, production): formulas that read the time
# (TODAY() or NOW()) are worked out again in every row, since a formula is
# not worked out on every read. A row written in between is worked out then
# too. Each table and each chunk of its rows goes on its own, so one that
# fails is logged and the rest still go. "Today" is the workspace's
# (Datum.time_zone).
class RecalculateTodayJob < ApplicationJob
  queue_as :default

  CHUNK = 500

  def perform
    tables.each do |table|
      keys = Computed::Plan.new(table).volatile_keys
      next if keys.empty?

      # Each chunk on its own: one that fails is logged and the rest still go.
      table.live_rows.in_batches(of: CHUNK) do |rows|
        Rows::Write.new(nil).recalculate(table, rows.pluck(:id), keys)
      rescue StandardError => error
        Rails.logger.error("Could not work out a chunk of table #{table.id}: #{error.class}: #{error.message}")
      end
    rescue StandardError => error
      Rails.logger.error("Could not work out the time-reading formulas of table #{table.id}: #{error.class}: #{error.message}")
    end
  end

  private
    def tables
      ids = Field.where(type: "formula").select { Computed::Formulas.volatile?(it.options["formula"]) }.map(&:table_id).uniq
      Page.where(id: ids, kind: "table", trashed_at: nil).to_a
    end
end

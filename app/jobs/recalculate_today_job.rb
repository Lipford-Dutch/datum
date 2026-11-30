# Formulas that read the time (TODAY() or NOW()) are worked out again in
# every row once the workspace's date has moved on, since a formula is not
# worked out on every read. A row written in between is worked out then
# too. It runs every 15 minutes (config/recurring.yml) and does the work
# only when the date in the workspace's zone (Workspace#time_zone, which an
# owner can change) is not the one it last worked out for, so midnight
# comes at the right time in any zone. Each table and each chunk of its
# rows goes on its own, so one that fails is logged and the rest still go.
class RecalculateTodayJob < ApplicationJob
  queue_as :default

  CHUNK = 500

  # force: work them out even when the date has not moved on.
  def perform(force: false)
    workspace = Workspace.current
    today = workspace.today
    return if !force && workspace.today_on == today

    Computed::TimeReading.tables.each { recalculate(it) }
    workspace.update_column(:today_on, today)
  end

  private
    def recalculate(table)
      keys = Computed::Plan.new(table).volatile_keys
      return if keys.empty?

      table.live_rows.in_batches(of: CHUNK) do |rows|
        Rows::Write.new(nil).recalculate(table, rows.pluck(:id), keys)
      rescue StandardError => error
        Rails.logger.error("Could not work out a chunk of table #{table.id}: #{error.class}: #{error.message}")
      end
    rescue StandardError => error
      Rails.logger.error("Could not work out the time-reading formulas of table #{table.id}: #{error.class}: #{error.message}")
    end
end

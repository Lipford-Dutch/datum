# The kind of BulkTask that adds an import's rows (BulkTask::KINDS "import"):
# each chunk of row numbers is read from the file (once per run), turned into
# values (Import::Cells) and added through Rows::Write#create_rows, partially:
# a value its field refuses is left out and reported. The chunk's rows and
# the import's progress are saved in one transaction, so a chunk done before
# a crash is skipped, never added twice. A chunk that raises is written row
# by row instead, so one bad row cannot stop the rest: that row is reported.
# Once the import is cancelling, the remaining chunks do nothing and the
# finish removes the table.
class Import::Run
  def self.stopped_message(task, _reason)
    "The import stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows."
  end

  # BulkTask#stop: the import cannot finish, so its table goes.
  def self.after_stop(task)
    Import.find_by(id: task.options["import"])&.failed
  end

  def initialize(task)
    @task = task
    @import = Import.find(task.options.fetch("import"))
    @writer = Rows::Write.new(task.member, import: @import)
  end

  # One chunk: the row numbers (from 0, below the header). Answers the rows added.
  def call(indexes)
    return 0 if state == "cancelling"

    Page.transaction do
      Page.uncached do
        next 0 if Import.where(id: @import.id).pick(:rows_done) >= indexes.last + 1

        rows = indexes.map { data.fetch(it) }
        values = rows.map { |_, cells| cells_to_values(cells) }
        results = write(values)
        refusals = rows.zip(values, results).flat_map { |(line, _), row_values, result| refusals_for(line, row_values, result) }
        @import.reload.record_chunk(last: indexes.last + 1, imported: results.count { it&.row }, refusals: refusals)
        results.count { it&.row }
      end
    end
  end

  # BulkTask#run, after the last chunk.
  def finish = @import.finish

  private
    def state = Import.uncached { Import.where(id: @import.id).pick(:state) }

    def table = @table ||= @task.table

    # The file's rows below the header, read once per run.
    def data = @data ||= @import.read_rows.drop(@import.header)

    def keys = @import.settings.fetch("keys")

    def column_names = @column_names ||= keys.to_h { |index, key| [ key, @import.columns[index.to_i]["name"] ] }

    # The primary field is text whatever its column was guessed as.
    def cells_to_values(cells)
      keys.each_with_object({}) do |(index, key), values|
        column = @import.columns[index.to_i]
        column = column.merge("type" => "text") if index.to_i == @import.primary
        value = Import::Cells.value(cells[index.to_i], column)
        values[key] = value unless value.nil?
      end
    end

    # The chunk in one go; if that raises, each row on its own.
    def write(values)
      Page.transaction(requires_new: true) { @writer.create_rows(table, values, partial: true) }
    rescue ActiveRecord::StatementTimeout, Access::Denied
      raise
    rescue StandardError => error
      Rails.logger.error("Import #{@import.id}: a chunk failed (#{error.class}: #{error.message}); writing its rows one by one")
      values.map do |row_values|
        Page.transaction(requires_new: true) { @writer.create_partial(table, row_values) }
      rescue ActiveRecord::StatementTimeout, Access::Denied
        raise
      rescue StandardError => row_error
        Rails.logger.error("Import #{@import.id}: a row failed: #{row_error.class}: #{row_error.message}")
        nil
      end
    end

    # [line, field, value, sentence] for each value left out of a row.
    def refusals_for(line, values, result)
      return [ [ line, "", "", "datum could not import this row." ] ] if result.nil?
      return result.problems.map { [ line, "", "", it ] } if result.row.nil?

      result.refused.map { |key, sentence| [ line, column_names[key], values[key].to_s, sentence ] }
    end
end

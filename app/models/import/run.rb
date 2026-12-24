# The kind of BulkTask that adds an import's rows (BulkTask::KINDS "import").
# The file is read as a stream (Import::Source), once per run, in order: each
# chunk of row numbers takes the next rows, turned into values
# (Import::Cells), and adds them through Rows::Write#create_rows, partially:
# a value its field refuses is left out and reported. A select's choices are
# added as their values first come (Fields::Shape#add_choice), in that order;
# into an existing table, only when the member left "Add these choices" on.
# The chunk's rows and the import's progress are saved in one transaction,
# so a chunk done before a crash is skipped, never added twice. A chunk that
# raises is written row by row instead, so one bad row cannot stop the rest:
# that row is reported. Once the import is cancelling, the remaining chunks
# do nothing and the finish removes a table created by the import.
class Import::Run
  def self.stopped_message(task, _reason)
    "The import stopped after #{task.done.to_fs(:delimited)} of #{task.total.to_fs(:delimited)} rows."
  end

  # BulkTask#stop: the import cannot finish, so report how far it got.
  def self.after_stop(task)
    Import.find_by(id: task.options["import"])&.failed
  end

  def initialize(task)
    @task = task
    @import = Import.find(task.options.fetch("import"))
    @writer = Rows::Write.new(task.member, import: @import)
    @shape = Fields::Shape.new(task.member, task.table, import: @import)
  end

  # One chunk: the row numbers (from 0, below the header). Answers the rows added.
  def call(indexes)
    return 0 if state == "cancelling"

    @task.member.reload # the writer's member too: they may have lost their role since the last chunk
    Page.transaction do
      Page.uncached do
        next 0 if Import.where(id: @import.id).pick(:rows_done) >= indexes.last + 1

        rows = data_rows(indexes)
        if @import.appending?
          fields = @import.target_fields
          raise Import::Refused unless keys.all? { |index, key| fields[key]&.type == @import.columns[index.to_i]["type"] }

          @column_names = fields.transform_values(&:name)
        end
        add_choices(rows) if @import.add_choices?
        values = rows.map { |_, cells| cells_to_values(cells) }
        results = write(values)
        refusals = rows.zip(values, results).flat_map { |(line, _), row_values, result| refusals_for(line, row_values, result) }
        @import.reload.record_chunk(last: indexes.last + 1, imported: results.count { it&.row }, refusals: refusals)
        results.count { it&.row }
      end
    end
  end

  # BulkTask#run, after the last chunk.
  def finish
    @import.finish
  ensure
    close
  end

  private
    def state = Import.uncached { Import.where(id: @import.id).pick(:state) }

    def table = @table ||= @task.table

    def keys = @import.settings.fetch("keys")

    def column_names = @column_names ||= keys.to_h { |index, key| [ key, @import.columns[index.to_i]["name"] ] }

    # The rows at indexes (data rows, below the header), read in order from
    # the file: a chunk asks for the rows after the last one read; anything
    # else (a retry from the start) reads the file from the start again.
    def data_rows(indexes)
      open_rows if @rows.nil? || indexes.first < @next
      skip_one while @next < indexes.first
      indexes.map do
        @next += 1
        @rows.next
      end
    end

    def skip_one
      @rows.next
      @next += 1
    end

    def open_rows
      close
      @file = Tempfile.new([ "datum-import", File.extname(@import.filename) ], binmode: true)
      @import.file.download { @file.write(it) }
      @file.flush
      source = Import::Source.new(@file.path, @import.format)
      @rows = source.to_enum(:each_row)
      @import.header.times { @rows.next }
      @next = 0
    end

    def close
      @file&.close!
      @file = nil
    end

    def select_fields
      @select_fields ||= keys.filter_map { |index, key| [ index.to_i, key ] if @import.columns[index.to_i]["type"].in?(Fields::Shape::SELECTS) && index.to_i != @import.primary }
    end

    # The choices this chunk's select values need that their fields lack yet
    # (a multi select's values are split at commas, as its field reads them).
    def add_choices(rows)
      select_fields.each do |index, key|
        multi = @import.columns[index]["type"] == "multi_select"
        names = rows.flat_map { |_, cells| multi ? cells[index].to_s.split(",").filter_map { Import::Cells.choice(it) } : Array(Import::Cells.choice(cells[index])) }.uniq(&:downcase)
        next if names.empty?

        field = Field.find_by!(table_id: table.id, key: key)
        known = field.value_type.choices.map { it["name"].downcase }
        names.reject { known.include?(it.downcase) }.each { @shape.add_choice(field.reload, it) }
      end
    end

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

# Many cells at once, as a paste sends them: values for existing rows, and
# new rows to add after the last. Each existing row goes through
# Rows::Write#update on its own (one transaction per row) and the new rows
# through Rows::Write#create_rows (one transaction per chunk), partially: a
# value its field refuses is reported, and the row's other values still save.
#
#   rows: [{ "id" => row id, "values" => { key => text } }]
#   add:  [{ "values" => { key => text } }]
#
# undo: a hash to fill with what undoing the batch takes: { row id => { key
# => [old, new] } } for the values changed, and "added" => [ids] for the rows
# added. Undo and redo send those back as rows with "expected" values, and
# the added rows with "trash" (undo) or "restore" (redo) set.
class Rows::Batch
  MAXIMUM_ROWS = 500

  class ReplayError < StandardError
    attr_reader :result

    def initialize(result)
      @result = result
      super(result.problems.to_sentence)
    end
  end

  # rows and added: the rows written, as Rows::Write left them. refused:
  # [{ row:, field:, message: }]. saved: how many values were accepted.
  # problems: sentences when the request itself has the wrong shape.
  Result = Data.define(:rows, :added, :refused, :saved, :problems) do
    def ok? = problems.empty?
  end

  def initialize(member, table)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
    @write = Rows::Write.new(member)
  end

  # Raises Access::Denied for a member who may not edit the table.
  def call(rows: [], add: [], undo: nil)
    raise Access::Denied, "#{@member&.name || "Nobody"} may not change #{@table.name}" unless Access.new(@member).allow?(:edit, @table)

    rows = Array(rows.presence)
    add = Array(add.presence)
    problems = shape_problems(rows, add)
    return Result.new(rows: [], added: [], refused: [], saved: 0, problems: problems) if problems.any?

    @undo = undo
    if rows.any? { it.key?("expected") }
      return replay(rows, add)
    end

    refused = []
    found = Access.new(@member).rows_of(@table).where(id: rows.map { it["id"].to_i }).index_by(&:id)
    # What the rows reach on other tables is worked out once, at the end (M6).
    written, added, saved = @write.deferring_linked { write_all(rows, add, found, refused) }
    Result.new(rows: written, added: added, refused: refused, saved: saved, problems: [])
  end

  private
    # Undo and redo are one operation. A stale cell anywhere rolls back
    # every row, including the change log and after-commit signals. Rows the
    # batch added go to the trash on undo and come back on redo, with the
    # values they had.
    def replay(rows, add)
      unless add.empty? && rows.all? { it["expected"].is_a?(Hash) && it["expected"].keys.sort == it["values"].keys.sort }
        return Result.new(rows: [], added: [], refused: [], saved: 0, problems: [ "Supply expected values for every cell." ])
      end

      trash, rows = rows.partition { it["trash"] }
      restore, rows = rows.partition { it["restore"] }
      Page.transaction(requires_new: true) do
        @write.bulk_restore(@table, restore.map { it["id"].to_i }) if restore.any?
        found = Access.new(@member).rows_of(@table).where(id: rows.pluck("id")).index_by(&:id)
        written = rows.map do |given|
          row = found.fetch(given["id"].to_i) { raise ActiveRecord::RecordNotFound }
          result = @write.update(row, given["values"], expected: given["expected"])
          raise ReplayError.new(result) unless result.ok?
          result.row
        end
        @write.bulk_trash(@table, trash.map { it["id"].to_i }) if trash.any?
        Result.new(rows: written, added: [], refused: [], saved: rows.sum { it["values"].size }, problems: [])
      end
    end

    # Each existing row in its own transaction, then the new ones in chunks.
    # Answers [rows written, rows added, values saved].
    def write_all(rows, add, found, refused)
      saved = 0
      written = rows.filter_map do |given|
        row = found[given["id"].to_i]
        unless row
          refused << { row: given["id"], field: nil, message: "This row is no longer in the table." }
          next
        end

        result = @write.update(row, given["values"], partial: true) { |edits| @undo[row.id] = edits if @undo }
        saved += note(result, given["values"], refused, row.id)
        result.row
      rescue Access::Denied # trashed since it was found
        refused << { row: row.id, field: nil, message: "This row is no longer in the table." }
        nil
      end
      results = @write.create_rows(@table, add.map { it["values"] }, partial: true)
      added = add.zip(results).filter_map do |given, result|
        saved += note(result, given["values"], refused, result.row.id)
        result.row
      end
      @undo["added"] = added.map(&:id) if @undo && added.any?
      [ written, added, saved ]
    end

    def note(result, values, refused, row_id)
      result.refused.each { |key, message| refused << { row: row_id, field: key, message: message } }
      values.size - result.refused.size
    end

    def shape_problems(rows, add)
      problems = []
      rows_ok = rows.all? { it.is_a?(Hash) && it["values"].is_a?(Hash) }
      add_ok = add.all? { it.is_a?(Hash) && it["values"].is_a?(Hash) }
      problems << "Rows must be a list of objects, each with an id and values." unless rows_ok
      problems << "Rows to add must be a list of objects, each with values." unless add_ok
      problems << "A batch can change at most #{MAXIMUM_ROWS} rows." if rows.size + add.size > MAXIMUM_ROWS
      problems
    end
end

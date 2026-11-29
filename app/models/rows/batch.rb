# Many cells at once, as a paste or a cleared selection sends them: values
# for existing rows, and new rows to add after the last. Each row goes
# through Rows::Write on its own (one transaction per row), partially: a
# value its field refuses is reported, and the row's other values still save.
#
#   rows: [{ "id" => row id, "values" => { key => text } }]
#   add:  [{ "values" => { key => text } }]
class Rows::Batch
  MAXIMUM_ROWS = 500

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
  def call(rows: [], add: [])
    raise Access::Denied, "#{@member&.name || "Nobody"} may not change #{@table.name}" unless Access.new(@member).allow?(:edit, @table)

    rows = Array(rows.presence)
    add = Array(add.presence)
    problems = shape_problems(rows, add)
    return Result.new(rows: [], added: [], refused: [], saved: 0, problems: problems) if problems.any?

    refused = []
    saved = 0
    found = Access.new(@member).rows_of(@table).where(id: rows.map { it["id"].to_i }).index_by(&:id)
    written = rows.filter_map do |given|
      row = found[given["id"].to_i]
      unless row
        refused << { row: given["id"], field: nil, message: "This row is no longer in the table." }
        next
      end

      result = @write.update(row, given["values"], partial: true)
      saved += note(result, given["values"], refused, row.id)
      result.row
    rescue Access::Denied # trashed since it was found
      refused << { row: row.id, field: nil, message: "This row is no longer in the table." }
      nil
    end
    added = add.filter_map do |given|
      result = @write.create_partial(@table, given["values"])
      unless result.ok?
        refused << { row: nil, field: nil, message: result.problems.to_sentence }
        next
      end

      saved += note(result, given["values"], refused, result.row.id)
      result.row
    end
    Result.new(rows: written, added: added, refused: refused, saved: saved, problems: [])
  end

  private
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

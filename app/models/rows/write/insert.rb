# Part of Rows::Write: new rows at the end of a table, in one statement, each
# with its stored values (already cast) as JSON and its title from the
# primary field. Read back in order, so the write path can log and signal
# them. A table always keeps a level free for its rows, so they fit the tree.
# A row sent through a public form has no member as its creator.
class Rows::Write::Insert
  def initialize(table, fields, member)
    @table = table
    @fields = fields
    @member = member
  end

  # values: [{ key => stored value }] -> the new rows, in that order.
  def call(values)
    return [] if values.empty?

    primary = @fields.find(&:primary?)
    first = (Page.where(parent_id: @table.id).maximum(:position) || -1) + 1
    now = Time.current
    Page.insert_all(values.each_with_index.map do |row_values, k|
      { parent_id: @table.id, kind: "row", title: row_values[primary.key].to_s, position: first + k,
        vals: JSON.generate(row_values), created_by_id: @member&.id, created_at: now, updated_at: now }
    end)
    rows = Page.where(parent_id: @table.id, position: first...(first + values.size)).order(:position).to_a
    files = @fields.select { it.type == "attachment" }.map(&:key)
    with_files = rows.select { |row| files.any? { row.values.key?(it) } }
    Rows::Write::Files.sync(with_files, @fields) if with_files.any?
    rows
  end
end

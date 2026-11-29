# Part of Rows::Write: the changes to one field in every row of a table at
# once, for Fields::Shape. In SQL, a statement per 500 rows, never a hash read
# earlier and written back.
class Rows::Write::Bulk
  def initialize(table, log:)
    @table = table
    @log = log
  end

  # Removes field's key from every row of the table, trashed rows too.
  def remove(field)
    rows = Page.rows.where(parent_id: @table.id).where("pages.vals -> ? IS NOT NULL", path(field))
    @log.removed(@table, field.key, path(field))
    ids = rows.ids
    rows.update_all([ "vals = json_remove(vals, ?)", path(field) ])
    Rows::Write::Files.sync(Page.where(id: ids), @table.fields.reload.to_a) if field.type == "attachment"
  end

  # Sets field's value in each row named: { row id => stored value or nil }.
  def replace(field, changed, old:, files:)
    return if changed.empty?

    changed.each_slice(500) do |slice|
      slice = slice.to_h
      map = JSON.generate(slice.transform_keys(&:to_s))
      # Each row takes its own value from the map, as JSON (nil removes the key).
      Page.rows.where(parent_id: @table.id, id: slice.keys).update_all([ <<~SQL.squish, field.key, map ])
        vals = json_patch(coalesce(vals, '{}'), json_object(?, ? -> ('$."' || pages.id || '"')))
      SQL
      @log.field_values(field.key, slice, old: old)
    end
    Rows::Write::Files.sync(Page.where(id: changed.keys), @table.fields.reload.to_a) if files
  end

  private
    def path(field) = "$.\"#{field.key}\""
end

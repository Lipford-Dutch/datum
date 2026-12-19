# Part of Rows::Write: changes to many rows at once. For Fields::Shape, one
# field in every row of a table; for clearing a selection, some fields in
# some rows. In SQL, never a hash read earlier and written back.
class Rows::Write::Bulk
  def initialize(table, log:)
    @table = table
    @log = log
  end

  # Removes field's key from every row of the table, trashed rows too. A
  # computed field's values are not logged: they were never edits.
  def remove(field)
    rows = Page.rows.where(parent_id: @table.id).where("pages.vals -> ? IS NOT NULL", path(field))
    @log&.removed(@table, field.key, path(field)) unless field.computed?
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

  # Removes keys from the rows of the table named by ids (outside the
  # trash), in one statement, logging each value removed. Answers the rows
  # that changed, read back, { row id => { key => nil } } for each, and
  # { row id => { key => old value } }.
  def clear(ids, keys, fields)
    return [ [], {}, {} ] if keys.empty?

    olds = Page.rows.untrashed.where(parent_id: @table.id, id: ids).pluck(:id, :vals).filter_map do |id, vals|
      values = vals.present? ? JSON.parse(vals).slice(*keys) : {}
      [ id, values ] if values.any?
    end.to_h
    return [ [], {}, {} ] if olds.empty?

    changed = Page.where(id: olds.keys)
    keys.each { |key| changed.update_all([ "vals = json_remove(vals, ?)", "$.\"#{key}\"" ]) }
    blank_title = keys.include?(fields.find(&:primary?).key) ? { title: "" } : {}
    changed.update_all(updated_at: Time.current, **blank_title)
    @log.cleared(olds)
    rows = Page.where(id: olds.keys).to_a
    Rows::Write::Files.sync(rows, fields) if fields.any? { it.type == "attachment" && keys.include?(it.key) }
    [ rows, olds.transform_values { |values| values.transform_values { nil } }, olds ]
  end

  # Sets field's value in the rows of the table named by ids (outside the
  # trash), in one statement, logging each row that changed. A nil value
  # removes the key. Answers [rows changed, { row id => old value }].
  def set(ids, field, value)
    olds = Page.rows.untrashed.where(parent_id: @table.id, id: ids).pluck(:id, :vals).filter_map do |id, vals|
      current = vals.present? ? JSON.parse(vals)[field.key] : nil
      [ id, current ] unless current == value
    end.to_h
    return [ [], {} ] if olds.empty?

    changed = Page.where(id: olds.keys)
    patch = JSON.generate({ field.key => value })
    title_sql = field.primary? ? ", title = ?" : ""
    binds = [ "vals = json_patch(coalesce(vals, '{}'), ?)#{title_sql}, updated_at = ?", patch ]
    binds << value.to_s if field.primary?
    binds << Time.current
    changed.update_all(binds)
    @log.field_values(field.key, olds.transform_values { value }, old: olds)
    [ Page.where(id: olds.keys).to_a, olds ]
  end

  private
    def path(field) = "$.\"#{field.key}\""
end

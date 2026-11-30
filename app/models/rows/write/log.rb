# Part of Rows::Write: the change log for rows. One change per field value
# that changed: page, field key, old and new value (nil is blank), member
# (or, for a public form, the form; for a rule, the rule), time, and (M13)
# the import it is part of.
class Rows::Write::Log
  def initialize(member, form: nil, import: nil, rule: nil)
    @member = member
    @form = form
    @import = import
    @rule = rule
  end

  # One row's changes: { key => [old, new] }. Returns { key => change id }.
  def values(row, changes)
    return {} if changes.empty?

    now = Time.current
    Change.insert_all(changes.map { |key, (old, new)| entry(row.id, key, old, new, now) }, returning: %w[id field_key])
      .rows.to_h { |id, key| [ key, id ] }
  end

  # New rows: each value they were added with. Returns { row id => { key =>
  # change id } }.
  def created(rows)
    now = Time.current
    entries = rows.flat_map { |row| row.values.map { |key, value| entry(row.id, key, nil, value, now) } }
    return {} if entries.empty?

    Change.insert_all(entries, returning: %w[id page_id field_key]).rows
      .each_with_object(Hash.new { |hash, key| hash[key] = {} }) { |(id, page_id, key), ids| ids[page_id][key] = id }
  end

  # Values blanked in many rows: { row id => { key => old value } }.
  def cleared(olds)
    now = Time.current
    entries = olds.flat_map { |id, values| values.map { |key, old| entry(id, key, old, nil, now) } }
    Change.insert_all(entries) if entries.any?
  end

  # One field's new value in many rows: { row id => new }, old: { row id => old }.
  def field_values(key, changes, old:)
    now = Time.current
    Change.insert_all(changes.map { |id, new| entry(id, key, old[id], new, now) })
  end

  # A field's value removed from every row of table that had one, read in SQL.
  def removed(table, key, path)
    Change.connection.exec_insert(Change.sanitize_sql([ <<~SQL.squish, { key: key, path: path, member: @member.id, now: Time.current, table: table.id } ]))
      INSERT INTO changes (page_id, field_key, old_value, new_value, member_id, created_at)
      SELECT id, :key, pages.vals -> :path, NULL, :member, :now FROM pages
      WHERE parent_id = :table AND kind = 'row' AND pages.vals -> :path IS NOT NULL
    SQL
  end

  private
    def entry(page_id, key, old, new, now)
      { page_id: page_id, field_key: key, old_value: old, new_value: new, member_id: @member&.id, form_id: @form&.id,
        import_id: @import&.id, rule_id: @rule&.id, created_at: now }
    end
end

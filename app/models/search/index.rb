# The search index (M13): a contentless SQLite FTS5 table, search_index, with
# one entry per page keyed by the page's id (title, body), so it holds no copy
# of the text. Kept current in the same transaction as the change that makes
# it stale: Rows::Write for a row's values and title (adding, editing,
# clearing, a field's values removed or replaced), Fields::Shape when a
# field's values read differently (a retype, a choice renamed), the page's
# own save for a title, the body save, and deleting for good. Pages in the
# trash stay in the index and are left out by the query (Search). A rebuild
# (bin/rails search:rebuild) repairs it.
module Search::Index
  BATCH = 200

  module_function

  # Plain pages and tables: title and body.
  def pages(pages)
    pages = Array(pages).reject(&:row?)
    return if pages.empty?

    bodies = bodies_of(pages.map(&:id))
    write(pages.map { [ it.id, it.title, bodies[it.id].to_s ] })
  end

  # Rows of table: title, text-like values and body. fields: the table's
  # fields, when the caller has them.
  def rows(table, rows, fields: table.fields.to_a)
    rows = Array(rows)
    return if rows.empty?

    bodies = bodies_of(rows.map(&:id))
    write(rows.map { |row| [ row.id, row.title, [ *Search::Text.values(row, fields).map(&:last), bodies[row.id] ].compact_blank.join("\n") ] })
  end

  # Every row of a table, trashed ones too (a restore brings them back).
  def table(table)
    fields = table.fields.reload.to_a
    Page.rows.where(parent_id: table.id).in_batches(of: BATCH) { |batch| rows(table, batch.to_a, fields: fields) }
  end

  # A page after its body or title changed, whatever its kind.
  def page(page)
    page.row? ? rows(page.parent, [ page ]) : pages([ page ])
  end

  def remove(ids)
    Array(ids).each_slice(BATCH) do |slice|
      Page.connection.exec_delete(Page.sanitize_sql([ "DELETE FROM search_index WHERE rowid IN (?)", slice ]))
    end
  end

  # The whole index again, from the pages as they are.
  def rebuild
    Page.transaction do
      Page.connection.execute("INSERT INTO search_index (search_index) VALUES ('delete-all')")
      Page.not_rows.in_batches(of: BATCH) { pages(it.to_a) }
      Page.where(kind: "table").find_each { table(it) }
    end
  end

  # [[id, title, body]]: each entry replaced.
  def write(entries)
    entries.each_slice(BATCH) do |slice|
      remove(slice.map(&:first))
      values = slice.map { "(?, ?, ?)" }.join(", ")
      Page.connection.exec_insert(Page.sanitize_sql([ "INSERT INTO search_index (rowid, title, body) VALUES #{values}", *slice.flatten ]))
    end
  end

  def bodies_of(ids)
    ActionText::RichText.where(record_type: "Page", record_id: ids, name: "body").to_h { [ it.record_id, Search::Text.body(it) ] }
  end
end

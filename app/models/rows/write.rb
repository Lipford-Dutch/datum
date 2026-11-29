# The one write path for rows: the only code that creates, updates, trashes,
# restores or reorders a row, or changes a row's vals. The web UI, the grid's
# JSON, and later the API, MCP, forms, rules and import all call it.
#
# Each write, in one transaction (SQLite begins it IMMEDIATE, and it reads
# uncached, so two writes to one row run one after the other):
#   - asks Access whether the member may edit;
#   - casts and validates each value through its field type, collecting every
#     problem as a sentence that names the field;
#   - merges only the keys that changed into vals, in SQL (json_patch on the
#     row as it is now), so two members editing different fields of a row
#     both keep their change;
#   - records one change per field that changed, and nothing when none did;
#   - sets the system fields (the title from the primary field, autonumbers,
#     updated_at);
#   - runs after_write, the one hook for what depends on a write.
# After commit it broadcasts a small JSON event on the table's stream.
class Rows::Write
  # A write that changed nothing still succeeds. problems are sentences; a
  # conflict means a value changed since the member read it (expected:).
  Result = Data.define(:row, :changed, :problems, :conflict) do
    def ok? = problems.empty?
  end

  attr_reader :member

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  # The Action Cable stream a table's changes go out on (TableChannel).
  def self.stream(table) = "table:#{table.id}"

  # Adds a row to table with values ({ field key => submitted value }).
  def create(table, values = {})
    raise ArgumentError, "not a table" unless table&.table?

    in_transaction(:edit, table) do
      fields = table.fields.reload.to_a
      cast, problems = cast_values(fields, values, row: nil)
      next refused(nil, problems) if problems.any?

      row = Page.add(parent: table, kind: "row", created_by: member, title: "")
      changed = cast.compact.merge(autonumbers(fields))
      write_values(row, fields, changed)
      log(row, changed.to_h { |key, value| [ key, [ nil, value ] ] })
      after_write(:created, row, changed)
      done(row, fields, changed, :created)
    rescue Page::Tree::InvalidMove => error
      refused(nil, [ "#{error.message}." ])
    end
  end

  # Changes some of row's values. With expected (the values the member saw,
  # { key => stored value }), a field they did not change is left alone, and
  # one they changed that someone else changed first is a conflict.
  def update(row, values, expected: nil)
    table = table_of(row)
    in_transaction(:edit, row) do
      fields = table.fields.reload.to_a
      current = current_values(row)
      cast, problems = cast_values(fields, values, row: row)
      next refused(row, problems) if problems.any?

      if expected
        cast = cast.reject { |key, value| same?(expected[key], value) }
        clashes = cast.keys.reject { same?(expected[it], current[it]) || same?(cast[it], current[it]) }
        next conflicted(row, fields, clashes) if clashes.any?
      end

      changed = cast.reject { |key, value| same?(current[key], value) }
      if changed.any?
        write_values(row, fields, changed)
        log(row, changed.to_h { |key, value| [ key, [ current[key], value ] ] })
        after_write(:changed, row, changed)
      end
      done(row, fields, changed, (:changed if changed.any?))
    end
  end

  def trash(row)
    table_of(row)
    in_transaction(:edit, row) do
      row.trash
      after_write(:trashed, row, {})
      done(row, [], {}, :trashed)
    end
  end

  def restore(row)
    table_of(row)
    in_transaction(:edit, row, trashed: true) do
      row.restore
      after_write(:restored, row, {})
      done(row, [], {}, :restored)
    rescue Page::Tree::InvalidMove => error
      refused(row, [ "#{error.message}." ])
    end
  end

  # Puts row just before the row before (nil: last) in its table. Only the
  # rows from there on shift, in one statement, so a table of 10,000 rows is
  # not renumbered.
  def move(row, before: nil)
    table = table_of(row)
    in_transaction(:edit, row) do
      before = nil if before && (before.parent_id != table.id || before.id == row.id || !before.row?)
      rows = Page.rows.where(parent_id: table.id).where.not(id: row.id)
      position =
        if before
          before = Page.find(before.id)
          rows.where("position > :position OR (position = :position AND id >= :id)", position: before.position, id: before.id)
            .update_all("position = position + 1")
          before.position
        else
          (rows.maximum(:position) || -1) + 1
        end
      Page.where(id: row.id).update_all(position: position, updated_at: Time.current)
      row.reload
      after_write(:moved, row, {})
      done(row, [], {}, :moved)
    end
  end

  # -- For Fields::Shape, inside its transaction: the bulk changes to every
  # row of a table. --

  # Removes a deleted field's values from every row of the table, logging
  # each one removed.
  def remove_field(table, field)
    allow! :edit, table
    path = json_path(field.key)
    rows = Page.rows.where(parent_id: table.id).where("pages.vals -> ? IS NOT NULL", path)
    Change.connection.exec_insert(Change.sanitize_sql([ <<~SQL.squish, { key: field.key, path: path, member: member.id, now: Time.current, table: table.id } ]))
      INSERT INTO changes (page_id, field_key, old_value, new_value, member_id, created_at)
      SELECT id, :key, pages.vals -> :path, NULL, :member, :now FROM pages
      WHERE parent_id = :table AND kind = 'row' AND pages.vals -> :path IS NOT NULL
    SQL
    ids = rows.ids
    rows.update_all([ "vals = json_remove(vals, ?)", path ])
    sync_files(Page.where(id: ids), table.fields.reload.to_a) if field.type == "attachment"
  end

  # Sets field's value in many rows at once: { row id => stored value or nil },
  # logging each one that changed. old: { row id => the value before };
  # files: true when the old or the new values are attachments.
  def replace_field(table, field, new_values, old:, files: false)
    allow! :edit, table
    changed = new_values.reject { |id, value| same?(old[id], value) }
    return if changed.empty?

    now = Time.current
    changed.each_slice(500) do |slice|
      slice = slice.to_h
      map = JSON.generate(slice.transform_keys(&:to_s))
      Page.rows.where(parent_id: table.id, id: slice.keys).update_all([ <<~SQL.squish, field.key, map ])
        vals = json_patch(coalesce(vals, '{}'), json_object(?, ? -> ('$."' || pages.id || '"')))
      SQL
      Change.insert_all(slice.map { |id, value| change_row(id, field.key, old[id], value, now) })
    end
    sync_files(Page.where(id: changed.keys), table.fields.reload.to_a) if files
  end

  private
    attr_reader :access

    def allow!(level, page, trashed: false)
      raise Access::Denied, "#{member&.name || "Nobody"} may not change #{page.name}" unless access.allow?(level, page, trashed: trashed)
    end

    def table_of(row)
      raise ArgumentError, "not a row" unless row&.row? && row.parent&.table?

      row.parent
    end

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the page as it is now (a check before the transaction could be answered
    # from a cache or overtaken). The result is broadcast after it commits, or
    # after the outer transaction does when there is one.
    def in_transaction(level, page, trashed: false)
      result = Page.transaction do
        Page.uncached do
          page.reload
          allow! level, page, trashed: trashed
          yield
        end
      end
      announce if result.ok? && @event
      result
    end

    def done(row, fields, changed, event)
      @event = event && [ row.parent, event, row, fields, changed ]
      Result.new(row: row, changed: changed, problems: [], conflict: false)
    end

    # Refusals come before anything is written, so there is nothing to undo.
    def refused(row, problems)
      @event = nil
      Result.new(row: row, changed: {}, problems: problems, conflict: false)
    end

    def conflicted(row, fields, keys)
      names = fields.select { it.key.in?(keys) }.map(&:name).to_sentence
      refused(row, [ "Someone else changed #{names} while you were editing. Reload to see their change." ])
        .with(conflict: true)
    end

    def announce
      table, event, row, fields, changed = @event
      @event = nil
      by_key = fields.index_by(&:key)
      broadcast(table, event, row, changed.to_h { |key, value| [ key, by_key[key]&.value_type&.json(value) ] })
    end

    # Broadcasts once the outermost transaction commits: a small signal, the
    # same for every member; the grid reads what it needs through Access.
    def broadcast(table, event, row, changed)
      payload = { event: event, row: row&.id, changed: changed, by: member&.id }
      ActiveRecord.after_all_transactions_commit do
        ActionCable.server.broadcast(self.class.stream(table), payload)
      end
    end

    # The hook for what follows a write, inside its transaction: M6
    # recalculates the formulas, lookups and rollups that depend on the
    # changed keys here, and M11 queues the webhooks for the event here.
    # event: :created, :changed, :trashed, :restored or :moved.
    def after_write(event, row, changed)
    end

    # { key => stored value } and the problems. Attachments are cast last, and
    # only when everything else is fine, so a refused write uploads nothing.
    def cast_values(fields, values, row:)
      by_key = fields.index_by(&:key)
      values = values.to_h.transform_keys(&:to_s)
      problems = []
      cast = {}
      files, others = values.partition { |key, _| by_key[key]&.type == "attachment" }
      (others + files).each do |key, raw|
        next if problems.any? && by_key[key]&.type == "attachment"

        field = by_key[key]
        next problems << "There is no field #{key.to_s.truncate(40)} in this table." unless field
        next problems << "#{field.name} is set by datum and cannot be changed." if field.value_type.system?

        cast[key] = field.value_type.cast(raw, row: row)
      rescue Field::Type::Invalid => invalid
        problems << invalid.message
      end
      [ cast, problems ]
    end

    # The row's values now, read inside the transaction.
    def current_values(row)
      vals = Page.where(id: row.id).pick(:vals)
      vals.present? ? JSON.parse(vals) : {}
    end

    def same?(old, new) = old == new

    # The merge: only the changed keys, into vals as it is in the database now.
    # A blank value removes its key (json_patch drops a key patched to null).
    def write_values(row, fields, changed)
      primary = fields.find(&:primary?)
      title = changed.key?(primary.key) ? changed[primary.key].to_s : nil
      Page.where(id: row.id).update_all([
        "vals = json_patch(coalesce(vals, '{}'), ?), title = coalesce(?, title), updated_at = ?",
        JSON.generate(changed), title, Time.current
      ])
      row.reload
      sync_files(Page.where(id: row.id), fields) if fields.any? { it.type == "attachment" && changed.key?(it.key) }
    end

    # Each new row's next number in every autonumber field; the last number
    # given is kept in the field, so a number is never given twice.
    def autonumbers(fields)
      fields.select { it.type == "autonumber" }.to_h do |field|
        number = field.options.fetch("last", 0).to_i + 1
        field.update!(options: field.options.merge("last" => number))
        [ field.key, number ]
      end
    end

    # Attaches the blobs the rows' attachment values name and purges the ones
    # no value names any more.
    def sync_files(rows, fields)
      keys = fields.select { it.type == "attachment" }.map(&:key)
      rows.each do |row|
        wanted = keys.flat_map { Array(row.values[it]) }.filter_map { ActiveStorage::Blob.find_signed(it)&.id }
        attached = row.files_attachments.to_a
        (wanted - attached.map(&:blob_id)).each { row.files.attach(ActiveStorage::Blob.find(it)) }
        attached.reject { it.blob_id.in?(wanted) }.each(&:purge_later)
      end
    end

    def log(row, changes)
      now = Time.current
      Change.insert_all(changes.map { |key, (old, new)| change_row(row.id, key, old, new, now) }) if changes.any?
    end

    def change_row(page_id, key, old, new, now)
      { page_id: page_id, field_key: key, old_value: old, new_value: new, member_id: member.id, created_at: now }
    end

    def json_path(key) = "$.\"#{key}\""
end

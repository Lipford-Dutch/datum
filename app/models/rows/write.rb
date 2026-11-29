# The one write path for rows: the only code that creates, updates, trashes,
# restores or reorders a row, or changes a row's vals. The web UI, the grid's
# JSON, and later the API, MCP, forms, rules and import all call it. The
# objects in rows/write/ are its parts and are called only from here.
#
# Each write, in one transaction (SQLite begins it IMMEDIATE, and it reads
# uncached, so two writes to one row run one after the other):
#   - asks Access whether the member may edit the page as it is now;
#   - casts and validates each value through its field type (Cast),
#     collecting every problem as a sentence that names the field;
#   - merges only the keys that changed into vals, in SQL (json_patch on the
#     row as it is now), so two members editing different fields of a row
#     both keep their change;
#   - records one change per field that changed, and nothing when none did (Log);
#   - sets the system fields (the title from the primary field, autonumbers,
#     updated_at) and attaches or purges files (Files);
#   - runs after_write, the one hook for what depends on a write.
# After commit it sends a small JSON signal on the table's stream (Signal).
# A paste writes partially (create_partial, update(..., partial: true)): a
# value its field refuses is left out and reported, and the rest are written.
class Rows::Write
  # A write that changed nothing still succeeds. problems are sentences; a
  # conflict means a value changed since the member read it (expected:).
  # refused: { key => sentence } for the values a partial write left out.
  Result = Data.define(:row, :changed, :problems, :conflict, :refused) do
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
  def create(table, values = {}) = add_row(table, values, partial: false)

  # The same, pasting: writes the values that cast, and reports the others
  # in the result's refused rather than refusing the whole row.
  def create_partial(table, values) = add_row(table, values, partial: true)

  def add_row(table, values, partial:)
    raise ArgumentError, "not a table" unless table&.table?

    in_transaction(:edit, table) do
      fields = table.fields.reload.to_a
      cast, problems, @refused = Cast.new(fields, row: nil).call(values, partial: partial)
      next refused(nil, problems) if problems.any? && !partial

      row = Page.add(parent: table, kind: "row", created_by: member, title: "")
      changed = cast.compact.merge(autonumbers(fields))
      write_values(row, fields, changed)
      logged(row, fields, changed.to_h { |key, value| [ key, [ nil, value ] ] })
      after_write(:created, row, changed)
      done(row, fields, changed, :created)
    rescue Page::Tree::InvalidMove => error
      refused(nil, [ "#{error.message}." ])
    end
  end

  # Changes some of row's values. With expected (the stored values the
  # member saw, as a form was rendered with them), a field they did not
  # change is left alone, and one they changed that someone else changed
  # first is a conflict.
  def update(row, values, expected: nil, partial: false)
    table = table_of(row)
    in_transaction(:edit, row) do
      fields = table.fields.reload.to_a
      current = current_values(row)
      cast, problems, @refused = Cast.new(fields, row: row).call(values, expected: expected, partial: partial)
      next refused(row, problems) if problems.any? && !partial

      if expected
        cast = cast.reject { |key, value| same?(expected[key], value) }
        clashes = cast.keys.reject { same?(expected[it], current[it]) || same?(cast[it], current[it]) }
        next conflicted(row, fields, clashes) if clashes.any?
      end

      changed = cast.reject { |key, value| same?(current[key], value) }
      if changed.any?
        write_values(row, fields, changed)
        logged(row, fields, changed.to_h { |key, value| [ key, [ current[key], value ] ] })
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

  # For Fields::Shape, inside its transaction: a deleted field's values out
  # of every row of the table, each one logged.
  def remove_field(table, field)
    allow! :edit, table
    Bulk.new(table, log: log).remove(field)
  end

  # For Fields::Shape, inside its transaction: field's value in many rows at
  # once ({ row id => stored value or nil }), each change logged. old: the
  # values before; files: true when the old or new values are attachments.
  def replace_field(table, field, new_values, old:, files: false)
    allow! :edit, table
    Bulk.new(table, log: log).replace(field, new_values.reject { |id, value| same?(old[id], value) }, old: old, files: files)
  end

  private :add_row

  private
    attr_reader :access

    def log = @log ||= Log.new(member)

    def allow!(level, page, trashed: false)
      raise Access::Denied, "#{member&.name || "Nobody"} may not change #{page.name}" unless access.allow?(level, page, trashed: trashed)
    end

    def table_of(row)
      raise ArgumentError, "not a row" unless row&.row? && row.parent&.table?

      row.parent
    end

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the page as it is now (a check before the transaction could be answered
    # from a cache or overtaken). The signal goes after it commits, or after
    # the outer transaction does when there is one.
    def in_transaction(level, page, trashed: false)
      @signal = nil
      @refused = {}
      result = Page.transaction do
        Page.uncached do
          page.reload
          allow! level, page, trashed: trashed
          yield
        end
      end
      @signal&.send_after_commit if result.ok?
      result
    end

    def done(row, fields, changed, event)
      @signal = event && Signal.new(row.parent, event, row: row, fields: fields, changed: changed, by: member)
      Result.new(row: row, changed: changed, problems: [], conflict: false, refused: @refused || {})
    end

    # Refusals come before anything is written, so there is nothing to undo.
    def refused(row, problems)
      Result.new(row: row, changed: {}, problems: problems, conflict: false, refused: {})
    end

    def conflicted(row, fields, keys)
      names = fields.select { it.key.in?(keys) }.map(&:name).to_sentence
      refused(row, [ "Someone else changed #{names} while you were editing. Reload to see their change." ])
        .with(conflict: true)
    end

    # The hook for what follows a write, inside its transaction: M6
    # recalculates the formulas, lookups and rollups that depend on the
    # changed keys here, and M11 queues the webhooks for the event here.
    # event: :created, :changed, :trashed, :restored or :moved.
    def after_write(event, row, changed)
    end

    # Logs a row's changes ({ key => [old, new] }); then (M10) notifies the
    # members a person field was set to, and signals the row's activity panel.
    def logged(row, fields, changes)
      ids = log.values(row, changes)
      Notifier.new(member).people_set(row, fields, changes, ids)
      Activity::Signal.new(row).send_after_commit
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
      Files.sync(Page.where(id: row.id), fields) if fields.any? { it.type == "attachment" && changed.key?(it.key) }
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
end

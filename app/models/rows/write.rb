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
# Many rows are added (create_rows) or cleared (clear) a chunk at a time, in
# one transaction and a few statements per chunk.
#
# A public form (M8) writes as itself, not a member: Rows::Write.new(nil,
# form: view). Access lets it add rows to its own table and nothing else,
# the change log names the form (changes.form_id), the new rows have no
# member as their creator, and the signal's "by" is null. It may only add
# rows: every other write refuses it.
class Rows::Write
  # A write that changed nothing still succeeds. problems are sentences; a
  # conflict means a value changed since the member read it (expected:).
  # refused: { key => sentence } for the values a partial write left out.
  Result = Data.define(:row, :changed, :problems, :conflict, :refused) do
    def ok? = problems.empty?
  end

  attr_reader :member, :form

  def initialize(member, form: nil)
    @member = member
    @form = form
    @access = Access.new(member, form: form)
  end

  # The Action Cable stream a table's changes go out on (TableChannel).
  def self.stream(table) = "table:#{table.id}"

  # Rows a create_rows or clear writes in one transaction.
  CHUNK = 200

  # Adds a row to table with values ({ field key => submitted value }).
  def create(table, values = {}) = create_rows(table, [ values ]).first

  # The same, pasting: writes the values that cast, and reports the others
  # in the result's refused rather than refusing the whole row.
  def create_partial(table, values) = create_rows(table, [ values ], partial: true).first

  # Adds rows to the end of table, in the order given, and answers a Result
  # for each. A row with a refused value is refused on its own (partial:
  # true writes it without that value) and the others are added. One
  # transaction per CHUNK rows: Access is asked, the fields read and the
  # positions counted once, the rows inserted in one statement and their
  # changes in another, and one signal goes out, so a paste or an import is
  # not a transaction and a dozen queries per row.
  def create_rows(table, list, partial: false)
    raise ArgumentError, "not a table" unless table&.table?

    list.each_slice(CHUNK).flat_map { add_rows(table, it, partial: partial) }
  end

  # Blanks the fields named by keys in the rows named by ids (rows of table
  # outside the trash; others are skipped), CHUNK rows per transaction, each
  # value logged. Answers how many values it blanked; yields the rows done
  # so far after each chunk. System fields are not cleared.
  def clear(table, ids, keys)
    raise ArgumentError, "not a table" unless table&.table?
    only_adds!

    done_rows = 0
    ids.each_slice(CHUNK).sum do |chunk|
      count = in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        clearable = fields.reject { it.value_type.system? }.map(&:key) & keys
        rows, cleared = Bulk.new(table, log: log).clear(chunk, clearable, fields)
        rows.each do |row|
          after_write(:changed, row, cleared.fetch(row.id))
          Activity::Signal.new(row).send_after_commit
        end
        @signal = Signal.new(table, :changed, rows: rows, fields: fields, changed: clearable.to_h { [ it, nil ] }, by: member) if rows.any?
        cleared.values.sum(&:size)
      end
      done_rows += chunk.size
      yield done_rows if block_given?
      count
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
    only_adds!
    allow! :edit, table
    Bulk.new(table, log: log).remove(field)
  end

  # For Fields::Shape, inside its transaction: field's value in many rows at
  # once ({ row id => stored value or nil }), each change logged. old: the
  # values before; files: true when the old or new values are attachments.
  def replace_field(table, field, new_values, old:, files: false)
    only_adds!
    allow! :edit, table
    Bulk.new(table, log: log).replace(field, new_values.reject { |id, value| same?(old[id], value) }, old: old, files: files)
  end


  private
    attr_reader :access

    # One chunk of create_rows, in one transaction.
    def add_rows(table, list, partial:)
      in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        casts = list.map { Cast.new(fields, row: nil).call(it, partial: partial) }
        taken = casts.each_index.select { |i| partial || casts[i][1].empty? }
        numbers = autonumbers(fields, taken.size)
        rows = Insert.new(table, fields, member).call(taken.each_with_index.map { |i, k| casts[i][0].compact.merge(numbers[k]) })
        change_ids = log.created(rows)
        rows.each do |row|
          notifier.people_set(row, fields, row.values.transform_values { [ nil, it ] }, change_ids[row.id])
          after_write(:created, row, row.values)
        end
        @signal = Signal.new(table, :created, rows: rows, fields: fields, by: member) if rows.any?
        results = taken.zip(rows).to_h do |i, row|
          [ i, Result.new(row: row, changed: row.values, problems: [], conflict: false, refused: casts[i][2]) ]
        end
        casts.each_index.map { |i| results[i] || refused(nil, casts[i][1]).with(refused: casts[i][2]) }
      end
    end

    def log = @log ||= Log.new(member, form: form)

    def notifier = @notifier ||= Notifier.new(member)

    def allow!(level, page, trashed: false)
      raise Access::Denied, "#{member&.name || "Nobody"} may not change #{page.name}" unless access.allow?(level, page, trashed: trashed)
    end

    # A public form adds rows and does nothing else, even to its own table.
    def only_adds!
      raise Access::Denied, "A form only adds rows" if form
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
          form&.reload # a link switched off a moment ago is off
          allow! level, page, trashed: trashed
          yield
        end
      end
      @signal&.send_after_commit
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
      notifier.people_set(row, fields, changes, ids)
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

    # For each of count new rows, its next number in every autonumber field;
    # the last number given is kept in the field, so a number is never given
    # twice.
    def autonumbers(fields, count)
      lists = fields.select { it.type == "autonumber" }.to_h do |field|
        last = field.options.fetch("last", 0).to_i
        field.update!(options: field.options.merge("last" => last + count)) if count.positive?
        [ field.key, (last + 1..last + count).to_a ]
      end
      Array.new(count) { |k| lists.transform_values { it[k] } }
    end
end

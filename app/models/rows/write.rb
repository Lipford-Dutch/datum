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
#   - runs after_write, the one hook for what depends on a write: from M6,
#     the links table and the partner's side follow a link's value (Links),
#     and the lookups, rollups and formulas that read what changed are worked
#     out again, here and on linked rows (Recalc), unlogged.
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
  # tasks: BulkTasks finishing what this write left for later (M6: a cell
  # with more than LinkChanges::LIMIT links changed).
  Result = Data.define(:row, :changed, :problems, :conflict, :refused, :tasks) do
    def initialize(row:, changed:, problems:, conflict:, refused:, tasks: [])
      super
    end

    def ok? = problems.empty?
  end

  BulkResult = Data.define(:changed, :problems) do
    def ok? = problems.empty?
  end

  BULK_UNSUPPORTED_TYPES = %w[attachment link].freeze

  attr_reader :member, :form, :import, :rule, :copy

  # import (M13): the Import these writes belong to. Their changes carry its
  # id, so the log shows the import as one event; M11's webhooks and M12's
  # rules can tell an import's rows by it in after_write (and batch or rate
  # limit them there).
  # copy (#96): a bulk copy (Tables::Duplicate's rows, the sample workspace).
  # It notifies nobody; the rows it adds are logged, fire webhooks and events
  # and set off rules as an import's do, and its later changes to those rows
  # (a copy's links to itself) are logged only. When it is a table, the
  # source of the copy, a value may name a file on one of that table's rows
  # (the copy shares the stored file) and a person field keeps a stored
  # member who is no longer active.
  def initialize(member, form: nil, import: nil, rule: nil, depth: 0, copy: nil)
    @member = member
    @form = form
    @import = import
    @rule = rule
    @copy = copy
    @depth = depth
    @access = rule ? Access.new(rule.created_by) : Access.new(member, form: form)
  end

  # The Action Cable stream a table's changes go out on (TableChannel).
  def self.stream(table) = "table:#{table.id}"

  # Rows a create_rows or clear writes in one transaction.
  CHUNK = 200
  # Tries at a write that meets a busy database.
  BUSY_TRIES = 2

  # Adds a row to table with values ({ field key => submitted value }).
  def create(table, values = {}) = create_rows(table, [ values ]).first

  # The same, pasting: writes the values that cast, and reports the others
  # in the result's refused rather than refusing the whole row.
  def create_partial(table, values) = create_rows(table, [ values ], partial: true).first

  # Adds rows to the end of table, in the order given, and answers a Result
  # for each. A row with a refused value is refused on its own (partial:
  # true writes it without that value) and the others are added; strict:
  # true (the API, M11) adds none of a chunk when any row of it is refused. One
  # transaction per CHUNK rows: Access is asked, the fields read and the
  # positions counted once, the rows inserted in one statement and their
  # changes in another, and one signal goes out, so a paste or an import is
  # not a transaction and a dozen queries per row.
  def create_rows(table, list, partial: false, strict: false)
    raise ArgumentError, "not a table" unless table&.table?

    list.each_slice(CHUNK).flat_map { add_rows(table, it, partial: partial, strict: strict) }
  end

  # A row's version (M11): its updated_at to the microsecond, as text. Any
  # edit of a value, the title or the body changes it; values datum works
  # out again (Recalc) do not. The API sends it as the row's ETag.
  def self.version(row) = (row.updated_at.to_r * 1_000_000).to_i.to_s

  # Blanks the fields named by keys in the rows named by ids (rows of table
  # outside the trash; others are skipped), CHUNK rows per transaction, each
  # value logged. Answers how many values it blanked; yields the rows done
  # so far after each chunk. System fields are not cleared.
  def clear(table, ids, keys, undo: nil)
    raise ArgumentError, "not a table" unless table&.table?
    only_adds!

    done_rows = 0
    ids.each_slice(CHUNK).sum do |chunk|
      count = in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        clearable = fields.select { clearable?(it) }.map(&:key) & keys
        rows, cleared, olds = Bulk.new(table, log: log).clear(chunk, clearable, fields)
        Search::Index.rows(table, rows, fields: fields) if Search::Text.affected?(fields, clearable) # M13
        batch = Recalc.new(member, plans: plans, later: @later)
        rows.each do |row|
          after_write(:changed, row, cleared.fetch(row.id), batch: batch, table: table)
          Activity::Signal.new(row).send_after_commit
        end
        rows.each(&:reload) if finish_batch(batch).any?
        webhooks.rows(:changed, table, rows, fields, changes: olds.transform_values { |values| values.transform_values { [ it, nil ] } })
        rules.rows(:changed, table, rows, before: rows.to_h { [ it.id, it.values.merge(olds.fetch(it.id, {})) ] })
        Event.record_batch!(rows.map { |row| { kind: "row.updated", page_id: row.id, table_id: table.id, member_id: member&.id, payload: { "fields" => cleared.fetch(row.id).keys } } })
        @signal = Signal.new(table, :changed, rows: rows, fields: fields, changed: clearable.to_h { [ it, nil ] }, by: member) if rows.any?
        undo&.merge!(olds.transform_values { |values| values.transform_values { [ it, nil ] } })
        cleared.values.sum(&:size)
      end
      done_rows += chunk.size
      yield done_rows if block_given?
      count
    end
  end

  # Validates and casts a single field value for bulk_update. Answers
  # [field, cast_value, problems].
  def cast_bulk_value(table, key, value, fields: nil)
    fields ||= table.fields.to_a
    field = fields.find { it.key == key.to_s }
    return [ nil, nil, [ "This table has no field #{key.to_s.truncate(40).inspect}." ] ] unless field
    return [ nil, nil, [ "#{field.name} is #{field.computed? ? "worked out" : "set"} by datum and cannot be changed." ] ] if field.value_type.system?
    return [ nil, nil, [ "#{field.name} cannot be bulk edited." ] ] if field.type.in?(BULK_UNSUPPORTED_TYPES)

    cast, problems, = Cast.new(fields, row: nil, access: access).call({ field.key => value })
    [ field, cast[field.key], problems ]
  end

  # Sets one editable field to value (or clears it when nil/blank) across all
  # live rows of table named by ids, CHUNK rows per transaction, with full
  # logging, recalculation, webhooks, rules, events and signals.
  def bulk_update(table, ids, key, value, undo: nil)
    raise ArgumentError, "not a table" unless table&.table?
    only_adds!

    if ids.empty?
      return in_transaction(:edit, table) do
        _, _, problems = cast_bulk_value(table, key, value, fields: table.fields.reload.to_a)
        BulkResult.new(changed: 0, problems: problems)
      end
    end

    total_changed = 0
    ids.each_slice(CHUNK) do |chunk|
      problems = nil
      count = in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        field, cast_value, problems = cast_bulk_value(table, key, value, fields: fields)
        next 0 if problems.any?

        rows, olds = Bulk.new(table, log: log).set(chunk, field, cast_value)
        next 0 if rows.empty?

        Search::Index.rows(table, rows, fields: fields) if Search::Text.affected?(fields, [ field.key ])
        batch = Recalc.new(member, plans: plans, later: @later)
        rows.each do |row|
          after_write(:changed, row, { field.key => cast_value }, batch: batch, table: table)
          Activity::Signal.new(row).send_after_commit
        end
        rows.each(&:reload) if finish_batch(batch).any?
        webhooks.rows(:changed, table, rows, fields, changes: olds.transform_values { |old| { field.key => [ old, cast_value ] } })
        rules.rows(:changed, table, rows, before: rows.to_h { [ it.id, it.values.merge(field.key => olds[it.id]) ] })
        Event.record_batch!(rows.map { |row| { kind: "row.updated", page_id: row.id, table_id: table.id, member_id: member&.id, payload: { "fields" => [ field.key ] } } })
        @signal = Signal.new(table, :changed, rows: rows, fields: fields, changed: { field.key => cast_value }, by: member)
        undo&.merge!(olds.transform_values { |old| { field.key => [ old, cast_value ] } })
        rows.size
      end
      return BulkResult.new(changed: total_changed, problems: problems) if problems&.any?

      total_changed += count
      yield total_changed if block_given?
    end
    BulkResult.new(changed: total_changed, problems: [])
  end

  # Moves many live rows of table to the trash, CHUNK rows per transaction.
  # Answers the ids of the rows moved to the trash.
  def bulk_trash(table, ids)
    raise ArgumentError, "not a table" unless table&.table?
    only_adds!

    if ids.empty?
      in_transaction(:edit, table) { [] }
      return []
    end

    trashed_ids = []
    ids.each_slice(CHUNK) do |chunk|
      in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        rows = Page.rows.untrashed.where(parent_id: table.id, id: chunk).to_a
        next if rows.empty?

        now = Time.current
        Page.where(id: rows.map(&:id)).update_all(trashed_at: now, updated_at: now)
        rows.each { it.trashed_at = now }
        batch = Recalc.new(member, plans: plans, later: @later)
        rows.each { |row| after_write(:trashed, row, {}, batch: batch, table: table) }
        finish_batch(batch)
        webhooks.rows(:trashed, table, rows, fields)
        Event.record_batch!(rows.map { |row| { kind: "row.deleted", page_id: row.id, table_id: table.id, member_id: member&.id } })
        @signal = Signal.new(table, :trashed, rows: rows, fields: fields, by: member)
        trashed_ids.concat(rows.map(&:id))
      end
      yield trashed_ids.size if block_given?
    end
    trashed_ids
  end

  # Restores many trashed rows of table (undoing a bulk trash), CHUNK rows
  # per transaction. Answers the ids of the rows restored.
  def bulk_restore(table, ids)
    raise ArgumentError, "not a table" unless table&.table?
    only_adds!

    if ids.empty?
      in_transaction(:edit, table) { [] }
      return []
    end

    restored_ids = []
    ids.each_slice(CHUNK) do |chunk|
      in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        rows = Page.rows.trashed.where(parent_id: table.id, id: chunk).to_a
        next if rows.empty?

        Page.where(id: rows.map(&:id)).update_all(trashed_at: nil, updated_at: Time.current)
        rows.each(&:reload)
        batch = Recalc.new(member, plans: plans, later: @later)
        rows.each { |row| after_write(:restored, row, {}, batch: batch, table: table) }
        rows.each(&:reload) if finish_batch(batch).any?
        webhooks.rows(:restored, table, rows, fields)
        Event.record_batch!(rows.map { |row| { kind: "row.restored", page_id: row.id, table_id: table.id, member_id: member&.id } })
        @signal = Signal.new(table, :restored, rows: rows, fields: fields, by: member)
        restored_ids.concat(rows.map(&:id))
      end
    end
    restored_ids
  end

  # Changes some of row's values. With expected (the stored values the
  # member saw, as a form was rendered with them), a field they did not
  # change is left alone, and one they changed that someone else changed
  # first is a conflict. With version (M11: the API's If-Match), any edit
  # of the row since that version is a conflict.
  def update(row, values, expected: nil, partial: false, version: nil)
    table = table_of(row)
    in_transaction(:edit, row) do
      next stale(row) if version && version.to_s != self.class.version(row)

      fields = table.fields.reload.to_a
      current = current_values(row)
      cast, problems, @refused = Cast.new(fields, row: row, access: access).call(values, expected: expected, partial: partial)
      next refused(row, problems).with(refused: @refused) if problems.any? && !partial

      if expected
        cast = cast.reject { |key, value| same?(expected[key], value) }
        clashes = cast.keys.reject { same?(expected[it], current[it]) || same?(cast[it], current[it]) }
        next conflicted(row, fields, clashes) if clashes.any?
      end

      changed = cast.reject { |key, value| same?(current[key], value) }
      changed, later = LinkChanges.split(fields, changed, current)
      tasks = later.map { |key, ops| link_task(row, key, ops) }
      if changed.any?
        write_values(row, fields, changed)
        Search::Index.rows(table, [ row ], fields: fields) if Search::Text.affected?(fields, changed.keys) # M13
        edits = changed.to_h { |key, value| [ key, [ current[key], value ] ] }
        yield edits if block_given?
        logged(row, fields, edits)
        changed = changed.merge(after_write(:changed, row, changed))
        unless copy # a bulk copy's rows were reported as added; filling them in is not news (#96)
          webhooks.rows(:changed, table, [ row ], fields, changes: { row.id => edits })
          rules.rows(:changed, table, [ row ], before: { row.id => current })
          Event.record!(kind: "row.updated", page: row, table: table, member: member, payload: { "fields" => edits.keys })
        end
      end
      done(row, fields, changed, (:changed if changed.any?)).with(tasks: tasks)
    end
  end

  def trash(row)
    table_of(row)
    in_transaction(:edit, row) do
      row.trash
      after_write(:trashed, row, {})
      webhooks.rows(:trashed, row.parent, [ row ], row.parent.fields.to_a)
      Event.record!(kind: "row.deleted", page: row, table: row.parent, member: member)
      done(row, [], {}, :trashed)
    end
  end

  def restore(row)
    table_of(row)
    in_transaction(:edit, row, trashed: true) do
      row.restore
      after_write(:restored, row, {})
      webhooks.rows(:restored, row.parent, [ row.reload ], row.parent.fields.to_a)
      Event.record!(kind: "row.restored", page: row, table: row.parent, member: member)
      done(row, [], {}, :restored)
    rescue Page::Tree::InvalidMove => error
      refused(row, [ "#{error.message}." ])
    end
  end

  # Puts row just before the row before (nil: last) in its table. Only the
  # rows from there on shift, in one statement, so a table of 10,000 rows is
  # not renumbered. A before row in the trash is refused: nothing can be
  # placed by it.
  def move(row, before: nil)
    table = table_of(row)
    in_transaction(:edit, row) do
      before = nil if before && (before.parent_id != table.id || before.id == row.id || !before.row?)
      next refused(row, [ "The row it was to go before is in the trash. Reload to see the rows as they are." ]) if before && Page.where(id: before.id).pick(:trashed_at)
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

  # Changes some of row's values and puts it before the row before (nil:
  # last), as one write: a card dropped at a place in another column. If
  # either part is refused, neither is written.
  def update_and_move(row, values, expected: nil, before: nil)
    result = nil
    Page.transaction do
      result = update(row, values, expected: expected)
      raise ActiveRecord::Rollback unless result.ok?

      moved = move(row, before: before)
      next if moved.ok?

      result = moved
      raise ActiveRecord::Rollback
    end
    result
  end

  # For Fields::Shape, inside its transaction: a deleted field's values out
  # of every row of the table, each one logged.
  # check: false when datum itself removes it (a link to a table deleted
  # for good); unlogged when no member does it.
  def remove_field(table, field, check: true)
    only_adds!
    allow! :edit, table if check
    Bulk.new(table, log: (log if member)).remove(field).tap { Search::Index.table(table) if Search::Text.searched?(field) }
  end

  # For Fields::Shape, inside its transaction: field's value in many rows at
  # once ({ row id => stored value or nil }), each change logged. old: the
  # values before; files: true when the old or new values are attachments.
  def replace_field(table, field, new_values, old:, files: false)
    only_adds!
    allow! :edit, table
    Bulk.new(table, log: log).replace(field, new_values.reject { |id, value| same?(old[id], value) }, old: old, files: files)
  end

  # Fields::Shape's table, whose field event already says its values may
  # have changed: its recalculation records no event of its own (Recalc).
  attr_accessor :field_event_on

  # Rows that a recalculation (rows/write/recalc.rb) works out at once in
  # Fields::Shape's transaction; a table with more gets a BulkTask.
  RECALCULATE_INLINE = 500

  # For Fields::Shape, inside its transaction, after the values of keys
  # changed in every row of table (a computed field added or pointed
  # elsewhere, a field deleted or retyped, a choice removed): every row's
  # computed fields that read them, here and on the tables that look them
  # up. Answers the BulkTasks started for tables too large to do at once.
  def recalculate_fields(table, keys)
    tasks = [ recalculate_table(table, keys) ]
    Field.where(table_id: table.id, type: "link").find_each do |link|
      partner = link.value_type.partner or next
      readers = Field.where(table_id: partner.table_id, type: %w[lookup rollup]).select do
        it.options["link"] == partner.key && keys.include?(it.options["field"])
      end
      tasks << recalculate_table(partner.table, readers.map(&:key)) if readers.any? && partner.table
    end
    tasks.compact
  end

  # Works out dirty (keys, or :all) again in every row of table outside the
  # trash: at once up to RECALCULATE_INLINE rows, otherwise in a BulkTask,
  # whose progress the grid shows. Answers the task, or nil.
  def recalculate_table(table, dirty)
    ids = table.live_rows.order(:position, :id).pluck(:id)
    return if ids.empty?
    if ids.size > RECALCULATE_INLINE && member
      return BulkTask.start(kind: "recalculate", table: table, member: member, items: ids,
        options: { "dirty" => dirty == :all ? "all" : Array(dirty) })
    end

    recalculate(table, ids, dirty, quiet: field_event_on)
    nil
  end

  # Works out dirty again in the rows named, and what that reaches through
  # links, in one transaction (joining one already open). Datum's own work:
  # it asks no access (the values follow from edits already allowed), and is
  # not logged. Answers how many rows changed. events: what goes into the
  # event feed (Recalc): one table.recalculated a table unless the work
  # follows an edit (:rows); quiet: a table whose own field event says it.
  def recalculate(table, ids, dirty, events: :table, quiet: nil)
    Page.transaction do
      Page.uncached do
        recalc = Recalc.new(member, plans: plans, later: @later, events: events, quiet: quiet)
        recalc.add(table, ids, dirty, here: true)
        finish_batch(recalc).size
      end
    end
  end

  # For a paste (Rows::Batch): each row is still written in its own
  # transaction, with its own computed values and its links' other side;
  # what those rows reach through links on other tables (a deal's rollup of
  # its tasks, a customer's of its deals) is collected and worked out once
  # at the end, in one transaction per table (a task past RECALCULATE_INLINE
  # rows), rather than once per row. 500 rows pasted into a table whose rows
  # feed two levels of rollups took 16.5 s worked out row by row.
  def deferring_linked(&)
    @later = Computed::Later.new
    rules.batch(&) # M12: the table's rules read once for the paste
  ensure
    later, @later = @later, nil
    later&.each do |table, keys, ids|
      if ids.size > RECALCULATE_INLINE && member
        BulkTask.start(kind: "recalculate", table: table, member: member, items: ids, options: { "dirty" => keys })
      else
        recalculate(table, ids, keys, events: :rows) # it follows the paste's edits
      end
    end
  end

  # For Page::Trash, deleting rows for good inside its transaction: the
  # rows linked to them keep their lists in step with the links left (the
  # deleted rows' lines go with them), unlogged, and what reads those lists
  # is worked out again (past Recalc::FANOUT rows, in a task of the member
  # deleting; by datum itself, here).
  def deleting_rows(ids)
    recalc = Recalc.new(member, plans: plans, later: @later, events: member ? :rows : :table) # nil: the 30-day purge
    recalc.links = Links.new(log: nil, recalc: recalc)
    recalc.links.deleting(ids) { yield }
    finish_batch(recalc)
  end


  private
    attr_reader :access

    # One chunk of create_rows, in one transaction.
    def add_rows(table, list, partial:, strict: false)
      in_transaction(:edit, table) do
        fields = table.fields.reload.to_a
        casts = list.map { Cast.new(fields, row: nil, access: access, copy_of: copy_of).call(it, partial: partial) }
        next casts.map { refused(nil, it[1]).with(refused: it[2]) } if strict && casts.any? { it[1].any? }

        taken = casts.each_index.select { |i| partial || casts[i][1].empty? }
        numbers = autonumbers(fields, taken.size)
        rows = Insert.new(table, fields, member).call(taken.each_with_index.map { |i, k| casts[i][0].compact.merge(numbers[k]) })
        Search::Index.rows(table, rows, fields: fields) # M13
        change_ids = log.created(rows)
        batch = Recalc.new(member, plans: plans, later: @later)
        batch.links = Links.new(log: log, recalc: batch)
        fields.select(&:link?).each { |link| batch.links.created(link, rows.to_h { [ it.id, it.values[link.key] ] }) }
        rows.each do |row|
          people_set(row, fields, row.values.transform_values { [ nil, it ] }, change_ids[row.id])
          after_write(:created, row, row.values, batch: batch, table: table)
        end
        rows.each(&:reload) if finish_batch(batch).any?
        webhooks.rows(:created, table, rows, fields)
        rules.rows(:created, table, rows)
        Event.record_batch!(rows.map { |row| { kind: "row.created", page_id: row.id, table_id: table.id, member_id: member&.id, payload: { "fields" => row.values.keys } } })
        @signal = Signal.new(table, :created, rows: rows, fields: fields, by: member) if rows.any?
        results = taken.zip(rows).to_h do |i, row|
          [ i, Result.new(row: row, changed: row.values, problems: [], conflict: false, refused: casts[i][2]) ]
        end
        casts.each_index.map { |i| results[i] || refused(nil, casts[i][1]).with(refused: casts[i][2]) }
      end
    end

    def log = @log ||= Log.new(member, form: form, import: import, rule: rule)

    # M11: the deliveries a write queues, in its transaction, once its
    # values (recalculated ones too) are final. Only the rows written fire
    # events: rows recalculated after it, the other side of a link, and a
    # table's shape changing (Fields::Shape) do not.
    def webhooks = @webhooks ||= Webhooks::Queue.new(member, form: form, rule: rule)

    # M12: the rules a write sets off, queued beside the webhooks, with the
    # same values: the rows written, once their values are final.
    def rules = @rules ||= Rules::Fire.new(depth: @depth, by: rule)

    # Whether clearing a selection may blank field: never a value datum sets
    # or works out, and a link only for a member who may view its table
    # (the same check a cell write makes, Field::Types::Link#writable_by?).
    def clearable?(field)
      return false if field.value_type.system?

      !field.link? || field.value_type.writable_by?(access)
    end

    public

    # The fields of keys that clearing would refuse, with why: { key => sentence }.
    def clear_refusals(table, keys)
      table.fields.select { it.key.in?(keys) && !clearable?(it) }.to_h do |field|
        [ field.key, field.link? ? field.value_type.hidden_sentence : "#{field.name} is #{field.computed? ? "worked out" : "set"} by datum and cannot be changed." ]
      end
    end

    private

    # Each table's Computed::Plan, kept for the life of this writer (a paste
    # writes up to 500 rows, one transaction each) and checked against the
    # table's fields every time it is used (Computed::Plans).
    def plans = @plans ||= Computed::Plans.new

    # The rest of a large link change, in the background after commit.
    def link_task(row, key, ops)
      BulkTask.create!(kind: "link", table: row.parent, member: member, items: ops, total: ops.size,
        options: { "row" => row.id, "key" => key }).tap { |task| ActiveRecord.after_all_transactions_commit { task.enqueue } }
    end

    def notifier = @notifier ||= Notifier.new(member)

    # A bulk copy notifies nobody (#96); every other write tells the members
    # a person field was set to.
    def people_set(...) = copy ? nil : notifier.people_set(...)

    def copy_of = copy.is_a?(Page) ? copy : nil

    def allow!(level, page, trashed: false)
      raise Access::Denied, "#{rule ? "The rule #{rule.name}" : member&.name || "Nobody"} may not change #{page.name}" unless access.allow?(level, page, trashed: trashed)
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
    #
    # A write that meets a busy database (SQLite waits up to its timeout for
    # another write) is tried once more, from the start; then the error goes
    # up (503 in a request). Busy only happens when the outermost IMMEDIATE
    # transaction begins, so nothing half done is ever tried again.
    def in_transaction(level, page, trashed: false)
      tries = BUSY_TRIES
      begin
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
      rescue ActiveRecord::StatementTimeout
        retry if (tries -= 1).positive?
        raise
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

    def stale(row)
      refused(row, [ "Someone else changed this row since you read it. Read it again to see their change." ]).with(conflict: true)
    end

    def conflicted(row, fields, keys)
      names = fields.select { it.key.in?(keys) }.map(&:name).to_sentence
      refused(row, [ "Someone else changed #{names} while you were editing. Reload to see their change." ])
        .with(conflict: true)
    end

    # The hook for what follows a write, inside its transaction: M6
    # recalculates the formulas, lookups and rollups that depend on the
    # changed keys here. M11's webhooks are queued just after it, by each
    # write, once the recalculated values are in (webhooks, above).
    # event: :created, :changed, :trashed, :restored or :moved. Answers the
    # computed values it changed in row ({ key => value }), so the row's own
    # signal carries them. Writes of many rows at once share a batch (a
    # Recalc), done once for all of them by finish_batch.
    def after_write(event, row, changed, batch: nil, table: row.parent)
      return {} if event == :moved

      recalc = batch || Recalc.new(member, plans: plans, later: @later)
      links = recalc.links ||= Links.new(log: log, recalc: recalc)
      case event
      when :created, :changed
        recalc.add(table, [ row.id ], event == :created ? :all : changed.keys, edited: true)
        # Rows added in a batch have their links written for all of them (Links#created).
        recalc.plan(table).links.each { links.sync(row, it, changed[it.key]) if changed.key?(it.key) } unless batch && event == :created
      when :trashed, :restored
        recalc.add(table, [ row.id ], :all) if event == :restored
        # The rows linked to it lose it from (or get it back into) what they show.
        recalc.plan(table).links.each do |link|
          partner = link.value_type.partner
          recalc.add(partner.table, Array(row.values[link.key]), [ partner.key ]) if partner&.table
        end
      end
      return {} if batch

      computed = finish_batch(recalc, written: row.id).fetch(row.id, {})
      row.reload if computed.any?
      computed
    end

    # Writes the partners' lists, works out what the writes reach, and
    # signals it after commit. written: the row whose own signal carries its
    # values. Answers { row id => { key => value } }.
    def finish_batch(recalc, written: nil)
      recalc.links&.flush
      changed = recalc.run
      recalc.finish(written: written)
      changed
    end

    # Logs a row's changes ({ key => [old, new] }); then (M10) notifies the
    # members a person field was set to, and signals the row's activity panel.
    def logged(row, fields, changes)
      ids = log.values(row, changes)
      people_set(row, fields, changes, ids)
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

# Part of Rows::Write: working out lookups, rollups and formulas again after
# a write, inside its transaction. Values it works out go into vals (a
# cache: the inputs and the links table are the truth) and are not logged:
# they are consequences, not edits.
#
# Work is a queue of items: some rows of one table, and the keys that
# changed (or may have) in them. For each item it works out the lookups and
# rollups that read through a changed link or are named, then the formulas
# the changes reach, in the graph's order; writes what changed, one
# statement per batch; and follows the links: rows on the other side whose
# lookups or rollups read a changed field (or whose formulas read the link,
# when a title changed) become the next items.
#
# Bounded: past FANOUT rows beyond the ones written, the rest of an item goes
# to a BulkTask ("recalculate") that does it in the background in chunks,
# and the grid marks those cells as recalculating meanwhile. After commit,
# one "recalculated" signal per table carries the new values of rows other
# than the one written (or asks the grid to read them again when they come
# from another table, which not every member may see).
#
# What it rewrote on rows nobody edited goes into the event feed (#97), and
# never as a delivery per row unless an edit caused it:
# - events: :rows (the work follows a member's, agent's, form's or rule's
#   edit of a row): a row.updated per row rewritten ({ fields,
#   recalculated: true }), with its webhooks as any row.updated. A table
#   with more than EVENT_ROWS such rows, or with rows left to a task (past
#   FANOUT), is one table.recalculated ({ fields, rows }) instead, with no
#   deliveries.
# - events: :table (the daily TODAY() and NOW(), a shape change, a chunk of
#   a task, the 30-day purge): one table.recalculated a table, no deliveries.
# - quiet: a table whose field event (Fields::Shape) already says it gets none.
# - events: nil records nothing.
class Rows::Write::Recalc
  FANOUT = 300
  STEPS = 1_000 # items at most in one run: a guard, since loops are refused when saved
  SIGNAL_ROWS = 500
  EVENT_ROWS = 500
  UNWORKABLE = "datum could not work this value out. Change the row or the field, and it is tried again."

  Item = Data.define(:table, :ids, :dirty, :edited)

  # The write's Rows::Write::Links, whose partners' lists are written
  # before the queue is worked.
  attr_accessor :links

  # member: who wrote (a task started here is theirs); nil for datum itself
  # (the daily job), which does everything inline.
  # later: where a paste collects the work its rows reach on other tables,
  # to do it once at the end (Rows::Write#deferring_linked) instead of once
  # per row.
  def initialize(member, now: Datum.now, plans: Computed::Plans.new, later: nil, events: :rows, quiet: nil)
    @member = member
    @events = events
    @quiet = quiet&.id
    @deferred = Set.new # tables with rows left to a task
    @written = Set.new # rows a member wrote: their own event says so
    @before = Hash.new { |hash, id| hash[id] = {} } # { row id => { key => value before this run } }
    @rewritten = Hash.new { |hash, table| hash[table] = Set.new } # { table => row ids }
    @later = later
    @now = now
    @queue = []
    @plans = plans
    @inline = 0
    @changed = Hash.new { |hash, id| hash[id] = {} }
    @signals = Hash.new { |hash, table| hash[table] = { values: {}, reread: Set.new } }
    @tasks = {}
  end

  # rows: ids of rows of table; dirty: the keys that changed (or :all, every
  # computed field); edited: a member wrote these rows, so the formulas that
  # read the time are worked out too, and updated time counts as changed.
  # here: these rows are done in this run whatever their number (a chunk of
  # a task, a table small enough to do at once); so are rows written.
  def add(table, ids, dirty, edited: false, here: edited)
    ids = Array(ids).uniq
    @written.merge(ids) if edited
    return if ids.empty? || (dirty != :all && dirty.empty?)

    # The rows written are always done here; rows they reach count towards FANOUT.
    unless here
      room = @member ? [ FANOUT - @inline, 0 ].max : ids.size
      defer(table, ids.drop(room), dirty) if room < ids.size
      ids = ids.first(room)
      return if ids.empty?

      @inline += ids.size
    end
    dirty = dirty == :all ? :all : Set.new(dirty)
    waiting = @queue.find { it.table.id == table.id && it.dirty == dirty && it.edited == edited }
    return waiting.ids.concat(ids - waiting.ids) if waiting

    @queue << Item.new(table: table, ids: ids, dirty: dirty, edited: edited)
  end

  # Rows that changed outside the queue (a partner's link mirrored by Links),
  # for the grid to read again.
  def touched(table, ids)
    @signals[table.id][:reread].merge(ids)
  end

  # Works the queue. Answers { row id => { key => value } }: what it changed.
  def run
    steps = 0
    while (item = @queue.shift)
      steps += 1
      raise "recalculation did not settle after #{STEPS} steps" if steps > STEPS

      process(item)
    end
    @changed
  end

  # After commit: the signals, and the tasks queued for what was too much
  # to do here. written: the row the write itself signals, left out here.
  def finish(written: nil)
    record_events(written)
    @tasks.each_value { |task| ActiveRecord.after_all_transactions_commit { task.enqueue } }
    @signals.each do |table_id, signal|
      values = signal[:values].except(written)
      reread = signal[:reread].to_a - [ written ]
      next if values.empty? && reread.empty?

      payload = { event: "recalculated", values: values.first(SIGNAL_ROWS).to_h, reread: reread.first(SIGNAL_ROWS) }
      payload[:reread_all] = true if values.size > SIGNAL_ROWS || reread.size > SIGNAL_ROWS
      stream = Rows::Write.stream_for_id(table_id)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
    end
  end

  def tasks = @tasks.values

  # One plan per table for this run (asked of the writer's kept plans once).
  def plan(table) = (@run_plans ||= {})[table.id] ||= @plans.for(table)

  private
    def process(item)
      plan = plan(item.table)
      return unless plan.computed? || plan.links.any?

      throughs = plan.throughs_for(item.dirty)
      formulas = plan.formulas_for(item.dirty == :all ? :all : item.dirty + throughs.map(&:key), volatile: item.edited)
      rows = Page.rows.untrashed.where(parent_id: item.table.id, id: item.ids)
        .select(:id, :kind, :parent_id, :title, :vals, :created_at, :updated_at).to_a
      return if rows.empty?

      results = throughs.any? || formulas.any? ? work_out(plan, rows, throughs, formulas) : {}
      write(item.table, rows, results)
      follow(plan, rows, item, results)
    end

    # { row id => { key => new stored value } } for what changed.
    def work_out(plan, rows, throughs, formulas)
      linked = linked_rows(rows, throughs)
      titles = titles_for(rows, plan, formulas)
      rows.each_with_object({}) do |row, results|
        new = row_values(plan, row, throughs, formulas, linked, titles)
        changed = new.reject { |key, value| row.values[key] == value }
        results[row.id] = changed if changed.any?
      end
    end

    # One row's new values. Each row on its own: one that cannot be worked
    # out shows an error in those fields, and the rest (and the write) go on.
    def row_values(plan, row, throughs, formulas, linked, titles)
      new = {}
      throughs.each { new[it.key] = through_value(it, row, linked) }
      return new if formulas.empty?

      inputs = plan.formula_inputs.to_h { [ it.key, Computed::Values.input(it, row, titles: titles) ] }
      new.each { |key, value| inputs[key] = Computed::Values.from_stored(plan.field(key), value) if inputs.key?(key) }
      formulas.each do |key|
        new[key] = Computed::Values.stored(plan.formulas.fetch(key).evaluate(inputs, now: @now))
        # What reads it gets the value as stored, read back (an error stays one),
        # exactly what a later write of the row would give it.
        inputs[key] = Computed::Values.from_stored(plan.field(key), new[key])
      end
      new
    rescue StandardError => error
      Rails.logger.error("Could not work out row #{row.id}: #{error.class}: #{error.message}")
      (throughs.map(&:key) + formulas).to_h { [ it, Computed::Values.failure(UNWORKABLE) ] }
    end

    def through_value(field, row, linked)
      type = field.value_type
      if (sentence = type.broken)
        return { "error" => sentence, "kind" => "formula", "root" => sentence }
      end

      target = type.target_field.value_type
      values = Array(row.values[type.link_field.key]).filter_map { linked[it] }.map { target.json(target.read(it)) }
      return type.reduce(values) if field.type == "rollup"

      failed = values.find { Field::Types::Computed.error?(it) }
      failed ? Field::Types::Through.passed_on(type.target_field, failed) : values.reject { it.nil? || it == [] }.presence
    end

    # The linked rows (outside the trash) the lookups and rollups read.
    def linked_rows(rows, throughs)
      keys = throughs.filter_map { it.value_type.link_field&.key }.uniq
      ids = rows.flat_map { |row| keys.flat_map { Array(row.values[it]) } }.uniq
      return {} if ids.empty?

      Page.rows.untrashed.where(id: ids).select(:id, :kind, :parent_id, :title, :vals, :created_at, :updated_at).index_by(&:id)
    end

    # Titles of the rows the formulas' link fields name.
    def titles_for(rows, plan, formulas)
      keys = plan.formula_inputs.select(&:link?).map(&:key)
      return {} if keys.empty? || formulas.empty?

      ids = rows.flat_map { |row| keys.flat_map { Array(row.values[it]) } }.uniq
      ids.empty? ? {} : Page.rows.untrashed.where(id: ids).pluck(:id, :title).to_h
    end

    # One statement per batch: each row takes its own changes from a map,
    # as JSON (a null removes the key). Not an edit, so updated_at stays.
    def write(table, rows, results)
      return if results.empty?

      plan = plan(table)
      before = rows.index_by(&:id)
      results.each do |id, changes|
        changes.each_key { |key| @before[id][key] = before[id].values[key] unless @before[id].key?(key) }
      end
      @rewritten[table].merge(results.keys)
      results.each_slice(500) do |slice|
        map = JSON.generate(slice.to_h { |id, changes| [ id.to_s, changes ] })
        Page.where(id: slice.map(&:first)).update_all([ <<~SQL.squish, map ])
          vals = json_patch(coalesce(vals, '{}'), ? -> ('$."' || pages.id || '"'))
        SQL
      end
      results.each do |id, changes|
        @changed[id].merge!(changes)
        changes.each do |key, value|
          if plan.foreign?(key) || plan.field(key)&.type.in?(%w[lookup rollup])
            @signals[table.id][:reread] << id
          else
            (@signals[table.id][:values][id] ||= {})[key] = value
          end
        end
      end
    end

    # The rows on the other side of each link field whose lookups or rollups
    # read a field that changed here, or whose formulas read the link (its
    # rows' titles) when a title changed.
    def follow(plan, rows, item, results)
      dirty = item.dirty
      primary = plan.fields.find(&:primary?)&.key
      updated = plan.fields.select { it.type == "updated_time" }.map(&:key)
      plan.links.each do |link|
        partner = plan.partner(link)
        next unless partner

        other = partner.table
        next unless other

        other_plan = plan(other)
        reads = other_plan.throughs.select { it.options["link"] == partner.key }
        titled = other_plan.formula_inputs.any? { it.key == partner.key }
        next if reads.empty? && !titled

        groups = Hash.new { |hash, keys| hash[keys] = [] }
        rows.each do |row|
          keys = (dirty == :all ? [] : dirty.to_a) + results.fetch(row.id, {}).keys
          keys += updated if item.edited
          wanted = reads.select { keys.include?(it.options["field"]) }.map(&:key)
          wanted << partner.key if titled && keys.include?(primary)
          groups[wanted.sort] += Array(row.values[link.key]) if wanted.any?
        end
        groups.each { |keys, ids| @later ? @later.add(other, ids, keys) : add(other, ids, keys) }
      end
    end

    # The events for the rows rewritten here and not written (see the top).
    def record_events(written)
      return unless @events

      @rewritten.each do |table, ids|
        next if table.id == @quiet

        changes = (ids - @written).delete(written).sort.to_h do |id|
          [ id, @changed[id].filter_map { |key, value| [ key, [ @before[id][key], value ] ] unless @before[id][key] == value }.to_h ]
        end.reject { |_, values| values.empty? }
        next if changes.empty?

        many = @events == :table || changes.size > EVENT_ROWS || @deferred.include?(table.id)
        many ? table_event(table, changes) : row_events(table, changes)
      end
    end

    def table_event(table, changes)
      Event.record!(kind: "table.recalculated", page: table, table: table, member: @member,
        payload: { "fields" => changes.values.flat_map(&:keys).uniq, "rows" => changes.size })
    end

    def row_events(table, changes)
      Event.record_batch!(changes.map do |id, values|
        { kind: "row.updated", page_id: id, table_id: table.id, member_id: @member&.id, payload: { "fields" => values.keys, "recalculated" => true } }
      end)
      rows = Page.rows.where(id: changes.keys).order(:id).to_a
      Webhooks::Queue.new(@member).rows(:changed, table, rows, plan(table).fields, changes: changes)
    end

    # Too many rows for this write: a task does them, after commit.
    def defer(table, ids, dirty)
      @deferred << table.id
      key = [ table.id, dirty == :all ? :all : dirty.to_a.sort ]
      if (task = @tasks[key])
        task.update!(items: (task.items + ids).uniq, total: (task.items + ids).uniq.size)
      else
        @tasks[key] = BulkTask.create!(kind: "recalculate", table: table, member: @member, items: ids, total: ids.size,
          options: { "dirty" => dirty == :all ? "all" : dirty.to_a })
      end
    end
end

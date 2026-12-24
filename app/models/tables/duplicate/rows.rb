# The kind of BulkTask that copies a table's rows into its copy (BulkTask::KINDS
# "duplicate", #96), started by Tables::Duplicate. Its items are the source's
# live rows, in order, as row ids; then, when the table links to itself, a
# ["links", row id] for each row with such a link.
#
# A row is copied through Rows::Write#create_rows as a bulk copy (copy: the
# source), so it notifies nobody, may share the source row's files and keeps
# a member who is no longer active. A link keeps the linked rows that are
# still live; a value a field refuses is left out and the row's others are
# written. Each value left out (a linked row in the trash counts as one) is
# counted by field, and the finished message says so. The ids of the copied rows are kept in
# the task (options "map": source row id => copy row id), saved in each
# chunk's transaction, so a chunk done again after a crash copies nothing
# twice; the second pass points the copy's links to itself at the copied
# rows through that map.
class Tables::Duplicate::Rows
  # Makes the task (queued once the copy commits) for copy's fields:
  # Tables::Duplicate::Fields after it ran.
  # views: the filters held back from copied views (Tables::Duplicate::RowFilters),
  # given back, naming the copied rows, once they are in.
  def self.start(member, source, copy, fields, views: {})
    ids = source.live_rows.ordered.pluck(:id)
    keys = fields.key_map.slice(*writable(source, fields))
    linked = fields.self_links.any? ? linked_rows(source, ids, fields.self_links.keys) : []
    items = ids + linked.map { [ "links", it ] }
    BulkTask.create!(kind: "duplicate", table: copy, member: member, items: items, total: items.size,
      options: { "source" => source.id, "rows" => ids.size, "keys" => keys, "self_links" => fields.self_links,
        "own" => fields.self_link_keys.filter_map { fields.key_map[it] }, "views" => views, "map" => {} })
  end

  # How long the copy's page keeps saying that values could not be copied.
  LOST_SHOWN_FOR = 1.day

  # The copy's task its page shows: one still going or stopped, or one
  # done lately that could not copy every value.
  def self.shown(table)
    task = table.bulk_tasks.where(kind: "duplicate").order(:id).last
    task if task && (!task.finished? || (lost_values?(task) && task.updated_at > LOST_SHOWN_FOR.ago))
  end

  def self.lost_values?(task) = task.options.fetch("refused", {}).values.sum.positive?

  def self.stopped_message(task, _reason)
    rows = task.options["rows"].to_i
    "The copy stopped after #{[ task.done, rows ].min.to_fs(:delimited)} of #{rows.to_fs(:delimited)} rows."
  end

  # The source's fields whose values are copied as they are: not worked out
  # or set by datum, and not a link to the table itself (the second pass).
  def self.writable(source, fields)
    source.fields.reject { it.computed? || it.value_type.system? || it.key.in?(fields.self_link_keys) }.map(&:key)
  end

  def self.linked_rows(source, ids, keys)
    Page.where(id: ids).filter_map { |row| row.id if keys.any? { Array(row.values[it]).any? } }
  end
  private_class_method :writable, :linked_rows

  def initialize(task)
    @task = task
  end

  # One chunk of items. Answers the rows copied.
  def call(items)
    rows, links = items.partition { it.is_a?(Integer) }
    Page.transaction do
      Page.uncached do
        open_source!
        stored = BulkTask.find(@task.id).options
        map = stored.fetch("map", {})
        @refused = stored.fetch("refused", {})
        copied = copy_rows(rows.reject { map.key?(it.to_s) }, map)
        link_rows(links.map(&:last), map)
        @task.update_columns(options: @task.options.merge("map" => map, "refused" => @refused))
        copied
      end
    end
  end

  # BulkTask#run, after the last chunk.
  def finish
    give_back_filters
    count = @task.count
    @task.update!(message: "Copied #{count.to_fs(:delimited)} #{count == 1 ? "row" : "rows"} into #{@task.table.name}.#{left_out_sentence}")
  end

  private
    # The source and the member as they are now, read again for each chunk
    # inside its transaction: a source restricted away from the member, put in
    # the trash or deleted while the copy runs ends it.
    def open_source!
      member = @task.member.reload
      @source = Page.find_by(id: @task.options["source"], kind: "table")
      raise Access::Denied unless @source && Access.new(member).allow?(:view, @source)

      @writer = Rows::Write.new(member, copy: @source)
    end

    def keys = @task.options.fetch("keys")

    # " 3 values could not be copied: 2 in Client, 1 in Lead." or "".
    def left_out_sentence
      refused = BulkTask.find(@task.id).options.fetch("refused", {})
      total = refused.values.sum
      return "" if total.zero?

      " #{total.to_fs(:delimited)} #{total == 1 ? "value" : "values"} could not be copied: #{refused.map { |name, n| "#{n.to_fs(:delimited)} in #{name}" }.join(", ")}."
    end

    # One more value left out of field (the copy's key).
    def refuse(key, count = 1)
      name = (@names ||= @task.table.fields.to_h { [ it.key, it.name ] })[key] || key
      @refused[name] = @refused.fetch(name, 0) + count
    end

    # The view filters held back, naming the copied rows now (safe to do
    # twice). A view whose filters a member changed meanwhile keeps theirs.
    def give_back_filters
      map = BulkTask.find(@task.id).options.fetch("map", {})
      own = @task.options.fetch("own", [])
      @task.options.fetch("views", {}).each do |id, filters|
        view = View.find_by(id: id, table_id: @task.table_id) or next
        mapped = Tables::Duplicate::RowFilters.mapped(filters, own, map)
        view.update!(filters: mapped) if view.filters.in?([ Tables::Duplicate::RowFilters.without(filters, own), mapped ])
      end
    end

    def self_links = @task.options.fetch("self_links", {})

    # Adds the rows, in order, and notes each in map (nil: no longer there).
    def copy_rows(ids, map)
      return 0 if ids.empty?

      found = Page.rows.untrashed.where(parent_id: @source.id, id: ids).index_by(&:id)
      present = ids.select { found.key?(it) }
      (ids - present).each { map[it.to_s] = nil }
      live = live_links(present.map { found.fetch(it) })
      results = @writer.create_rows(@task.table, present.map { values(found.fetch(it), live) }, partial: true)
      present.zip(results).each do |id, result|
        map[id.to_s] = result.row&.id
        result.refused.each_key { refuse(it) }
      end
      results.count { it.row }
    end

    def values(row, live)
      keys.each_with_object({}) do |(source_key, copy_key), out|
        raw = row.values[source_key]
        if (targets = live[source_key])
          kept = Array(raw).select { targets.include?(it) }
          refuse(copy_key, Array(raw).size - kept.size) if kept.size < Array(raw).size
          raw = kept
        end
        next if raw.nil? || raw == false || (raw.is_a?(Array) && raw.empty?)

        out[copy_key] = raw.is_a?(Numeric) ? raw.to_s : raw
      end
    end

    # For each copied link to another table: the ids among rows' values of
    # rows that are still live there. { source key => Set of ids }.
    def live_links(rows)
      @links ||= @source.fields.select { it.link? && keys.key?(it.key) }.to_h { [ it.key, it.options["table"] ] }
      @links.to_h do |key, table_id|
        ids = rows.flat_map { Array(it.values[key]) }.uniq
        [ key, Page.rows.untrashed.where(parent_id: table_id, id: ids).pluck(:id).to_set ]
      end
    end

    # The copy's links to itself, pointed at the copied rows.
    def link_rows(ids, map)
      ids.each do |id|
        copy_row = Page.find_by(id: map[id.to_s]) or next
        source_row = Page.find_by(id: id) or next
        values = self_links.to_h do |source_key, copy_key|
          wanted = Array(source_row.values[source_key])
          kept = wanted.filter_map { map[it.to_s] }
          refuse(copy_key, wanted.size - kept.size) if kept.size < wanted.size
          [ copy_key, kept ]
        end
        result = @writer.update(copy_row, values.reject { |_, list| list.empty? }, partial: true)
        result.refused.each_key { refuse(it) }
      end
    end
end

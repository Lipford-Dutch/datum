# Duplicates a table's fields and views into a new table beside it,
# optionally with its rows. Keeps field types, select choices (with their
# stable ids and colors), links (Tables::Duplicate::Fields), lookups,
# rollups, formulas (remapping field keys to the copy's fields) and views
# (filters, sorts, grouping, row height, summaries and board and calendar
# settings).
#
# A table restricted on itself gives the copy the same list of members, in
# the transaction that makes it (#96); a restriction from a page above
# applies already, as the copy has the same parent. Never duplicated:
# webhooks, rules, other shares, public links, form public tokens, comments
# and change history.
#
# Rows are copied in the background, by a BulkTask of kind "duplicate"
# (Tables::Duplicate::Rows), made in the same transaction; the request
# answers with the table and the task at once.
class Tables::Duplicate
  # left_out: the names of the source's fields the copy does not have, and
  # the view filters it leaves out (Tables::Duplicate::RowFilters).
  Result = Data.define(:table, :problems, :task, :left_out) do
    def initialize(table:, problems:, task: nil, left_out: [])
      super
    end

    def ok? = problems.empty?
  end

  attr_reader :member, :source

  def initialize(member, source)
    raise ArgumentError, "not a table" unless source&.table?

    @member = member
    @source = source
    @access = Access.new(member)
  end

  # The other tables this one links to that would each gain a link field to
  # the copy: those the member may change.
  def linked_tables = targets.select { access.allow?(:edit, it) }

  # Those the member may see but not change: links to them are left out.
  def unchangeable_tables = targets.select { access.allow?(:view, it) && !access.allow?(:edit, it) }

  def call(name: nil, include_rows: false, copy_links: true)
    allow!
    target_parent = destination_parent!
    title = name.to_s.strip.presence || "Copy of #{source.name}".truncate(Page::TITLE_MAXIMUM)
    include_rows = cast(include_rows)
    copy_links = copy_links.nil? || cast(copy_links)

    copy = task = left_out = nil
    ActiveRecord::Base.transaction do
      copy = Page.add_table(created_by: member, parent: target_parent, title: title)
      keep_restriction(copy)
      fields = Tables::Duplicate::Fields.new(member, source, copy, copy_links: copy_links).call
      held = copy_views(copy, fields)
      task = Tables::Duplicate::Rows.start(member, source, copy, fields, views: held) if include_rows
      left_out = fields.left_out + lost_conditions(fields.key_map) +
        (include_rows ? [] : held_sentences(copy, held, fields.self_link_keys.filter_map { fields.key_map[it] }))
    end

    task&.enqueue
    Result.new(table: copy, problems: [], task: task, left_out: left_out)
  rescue Access::Denied => denied
    Result.new(table: nil, problems: [ denied.message ])
  rescue ActiveRecord::RecordInvalid => invalid
    Result.new(table: nil, problems: invalid.record.errors.full_messages)
  end

  private
    attr_reader :access

    def cast(value) = ActiveModel::Type::Boolean.new.cast(value) || false

    def targets
      @targets ||= source.fields.ordered.select(&:link?).filter_map { it.value_type.target }.reject { it.id == source.id }.uniq
    end

    # The source's own list, member for member, at the same levels: the
    # copy is never open to more members than the source.
    def keep_restriction(copy)
      return unless source.restricted?

      source.shares.for_members.find_each do |share|
        copy.shares.create!(member_id: share.member_id, level: share.level, created_by: member)
      end
      copy.update_columns(restricted: true)
      ActiveRecord.after_all_transactions_commit { copy.signal_sharing_changed }
    end

    def allow!
      raise Access::Denied, "#{member&.name || "Nobody"} may not duplicate #{source.name}" unless access.allow?(:edit, source)
    end

    def destination_parent!
      return nil unless source.parent

      raise Access::Denied, "#{member&.name || "Nobody"} may not add a table inside #{source.parent.name}" unless access.allow?(:edit, source.parent)

      source.parent
    end

    # Answers the filters held back from each copied view, as { view id =>
    # its whole filters } (Tables::Duplicate::RowFilters).
    def copy_views(copy, fields)
      key_map = fields.key_map
      own = fields.self_link_keys.filter_map { key_map[it] }
      held = {}
      default_views = copy.views.to_a
      source_views = source.views.ordered.to_a
      return held if source_views.empty?

      source_views.each_with_index do |view, index|
        copied = copy.views.new(
          name: view.name,
          layout: view.layout,
          position: index,
          filters: Tables::Duplicate::RowFilters.without(remap_filters(view.filters, key_map), own),
          sorts: remap_sorts(view.sorts, key_map),
          group_by: remap_group_by(view.group_by, key_map),
          hidden_fields: remap_keys(view.hidden_fields, key_map),
          field_order: remap_keys(view.field_order, key_map),
          field_widths: remap_hash(view.field_widths, key_map),
          summaries: remap_hash(view.summaries, key_map),
          frozen_fields: view.frozen_fields,
          row_height: view.row_height,
          card_fields: remap_keys(view.card_fields, key_map),
          hidden_columns: Array(view.hidden_columns).dup,
          collapsed_columns: Array(view.collapsed_columns).dup,
          date_field: key_map[view.date_field],
          end_date_field: key_map[view.end_date_field],
          form_settings: remap_form_settings(view.form_settings, key_map)
        )
        copied.table = copy
        copied.fit_to_fields!
        filters = remap_filters(view.filters, key_map)
        held[copied.id.to_s] = filters if Tables::Duplicate::RowFilters.named(filters, own).any?
      end

      default_views.each(&:destroy!) if copy.views.reload.count > default_views.size
      copy.fit_views!
      held
    end

    # "the Blocked view's filter on Depends on", for each view held back from.
    def held_sentences(copy, held, own)
      names = copy.fields.to_h { [ it.key, it.name ] }
      held.flat_map do |id, filters|
        view = copy.views.find(id)
        Tables::Duplicate::RowFilters.named(filters, own).uniq.map { "the filter on #{names[it]} in #{view.name}" }
      end
    end

    # The filters, sorts and groupings of the source's views that name a
    # field the copy does not have, so the copied view goes without them:
    # "the filter on Client in Open jobs".
    def lost_conditions(key_map)
      names = source.fields.to_h { [ it.key, it.name ] }
      lost = ->(key) { key.present? && !key_map.key?(key.to_s) }
      source.views.ordered.flat_map do |view|
        filters = filter_fields(view.filters).select(&lost).uniq.map { "the filter on #{names[it] || "a deleted field"} in #{view.name}" }
        sorts = Array(view.sorts).filter_map { it["field"] if it.is_a?(Hash) }.select(&lost).map { "the sort on #{names[it] || "a deleted field"} in #{view.name}" }
        group = [ view.group_by.is_a?(Hash) ? view.group_by["field"] : nil ].select(&lost).map { "the grouping by #{names[it] || "a deleted field"} in #{view.name}" }
        filters + sorts + group
      end
    end

    def filter_fields(filters)
      Array(filters).flat_map do |filter|
        next [] unless filter.is_a?(Hash)

        filter.key?("any") ? filter_fields(filter["any"]) : [ filter["field"] ]
      end
    end

    def remap_keys(list, key_map)
      Array(list).filter_map { key_map[it.to_s] }
    end

    def remap_hash(hash, key_map)
      return {} unless hash.is_a?(Hash)

      hash.each_with_object({}) do |(key, value), out|
        mapped = key_map[key.to_s]
        out[mapped] = value if mapped
      end
    end

    def remap_sorts(sorts, key_map)
      Array(sorts).filter_map do |sort|
        next unless sort.is_a?(Hash)

        mapped = key_map[sort["field"].to_s]
        sort.merge("field" => mapped) if mapped
      end
    end

    def remap_group_by(group_by, key_map)
      return nil unless group_by.is_a?(Hash)

      mapped = key_map[group_by["field"].to_s]
      group_by.merge("field" => mapped) if mapped
    end

    def remap_filters(filters, key_map)
      Array(filters).filter_map do |filter|
        next unless filter.is_a?(Hash)

        if filter.key?("any")
          kept = remap_filters(filter["any"], key_map)
          { "any" => kept } if kept.any?
        else
          mapped = key_map[filter["field"].to_s]
          filter.merge("field" => mapped) if mapped
        end
      end
    end

    def remap_form_settings(settings, key_map)
      return {} unless settings.is_a?(Hash)

      copy = settings.deep_dup
      if copy["fields"].is_a?(Array)
        copy["fields"] = copy["fields"].filter_map do |entry|
          next unless entry.is_a?(Hash)

          mapped = key_map[entry["key"].to_s]
          entry.merge("key" => mapped) if mapped
        end
      end
      copy
    end
end

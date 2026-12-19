# Duplicates a table's schema and views into a new table, optionally copying
# its live rows through Rows::Write. Preserves field types, select choices
# (with their stable ids and colors), formulas (remapping field keys to the
# new table's fields) and views (including filters, sorts, grouping, row
# height, summaries and board/calendar settings). Never duplicates webhooks,
# rules, shares, public links, form public tokens, comments or change history.
class Tables::Duplicate
  Result = Data.define(:table, :problems) do
    def ok? = problems.empty?
  end

  attr_reader :member, :source

  def initialize(member, source)
    raise ArgumentError, "not a table" unless source&.table?

    @member = member
    @source = source
    @access = Access.new(member)
  end

  def call(name: nil, include_rows: false)
    allow!
    target_parent = destination_parent!
    title = name.to_s.strip.presence || "Copy of #{source.name}".truncate(Page::TITLE_MAXIMUM)
    include_rows = ActiveModel::Type::Boolean.new.cast(include_rows)

    copy = nil
    key_map = {}
    ActiveRecord::Base.transaction do
      copy = Page.add_table(created_by: member, parent: target_parent, title: title)
      key_map = copy_fields(copy)
      copy_views(copy, key_map)
    end

    copy_rows(copy, key_map) if include_rows
    Result.new(table: copy, problems: [])
  rescue Access::Denied => denied
    Result.new(table: nil, problems: [ denied.message ])
  rescue ActiveRecord::RecordInvalid => invalid
    Result.new(table: nil, problems: invalid.record.errors.full_messages)
  end

  private
    attr_reader :access

    def allow!
      raise Access::Denied, "#{member&.name || "Nobody"} may not duplicate #{source.name}" unless access.allow?(:edit, source)
    end

    def destination_parent!
      return nil unless source.parent

      raise Access::Denied, "#{member&.name || "Nobody"} may not add a table inside #{source.parent.name}" unless access.allow?(:edit, source.parent)

      source.parent
    end

    def copy_fields(copy)
      source_fields = source.fields.ordered.to_a
      source_primary = source_fields.find(&:primary?)
      copy_primary = copy.primary_field
      key_map = {}

      if source_primary
        copy_primary.update!(name: source_primary.name, options: source_primary.options.deep_dup)
        key_map[source_primary.key] = copy_primary.key
      end

      others = source_fields.reject(&:primary?)

      # Pass 1: plain, select, and system fields.
      others.reject { it.link? || it.computed? }.each do |field|
        options = field.options.deep_dup
        options["last"] = 0 if field.type == "autonumber"
        created = copy.fields.create!(name: field.name, type: field.type, position: field.position, options: options)
        key_map[field.key] = created.key
      end

      # Pass 2: link fields (only when the member can edit the linked table,
      # creating a fresh partner field rather than reusing external IDs).
      others.select(&:link?).each do |field|
        target = field.value_type.target
        next unless target

        target_id = target.id == source.id ? copy.id : target.id
        next unless target_id == copy.id || access.allow?(:edit, target)

        result = Fields::Shape.new(member, copy).add(
          name: field.name,
          type: "link",
          options: { "table" => target_id, "many" => field.value_type.many? }
        )
        next unless result.ok?

        result.field.update_column(:position, field.position)
        key_map[field.key] = result.field.key
      end

      # Pass 3: lookups and rollups whose link field was copied.
      others.select { it.type.in?(%w[lookup rollup]) }.each do |field|
        new_link_key = key_map[field.options["link"]]
        next unless new_link_key

        options = field.options.deep_dup
        options["link"] = new_link_key
        source_link = source_fields.find { it.key == field.options["link"] }
        if source_link&.options&.dig("table") == source.id
          options["field"] = key_map[options["field"]] || options["field"]
        end
        created = copy.fields.create!(name: field.name, type: field.type, position: field.position, options: options)
        key_map[field.key] = created.key
      end

      # Pass 4: formulas. Create records first so every formula gets its new
      # key in key_map, then rewrite canonical {f<id>} references.
      formula_pairs = others.select { it.type == "formula" }.map do |field|
        created = copy.fields.create!(name: field.name, type: "formula", position: field.position, options: field.options.deep_dup)
        key_map[field.key] = created.key
        [ field, created ]
      end

      formula_pairs.each do |original, created|
        canonical = original.options["formula"].to_s.gsub(/\{(f\d+)\}/) { "{#{key_map.fetch(Regexp.last_match(1), Regexp.last_match(1))}}" }
        created.update_column(:options, created.options.merge("formula" => canonical))
      end

      copy.fields.reload.ordered.each_with_index do |field, index|
        field.update_column(:position, index) if field.position != index
      end
      copy.fields.reload
      key_map
    end

    def copy_views(copy, key_map)
      default_views = copy.views.to_a
      source_views = source.views.ordered.to_a
      return if source_views.empty?

      source_views.each_with_index do |view, index|
        copied = copy.views.new(
          name: view.name,
          layout: view.layout,
          position: index,
          filters: remap_filters(view.filters, key_map),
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
      end

      default_views.each(&:destroy!) if copy.views.reload.count > default_views.size
      copy.fit_views!
    end

    def copy_rows(copy, key_map)
      source_fields = source.fields.ordered.to_a
      writable = source_fields.select do |field|
        key_map.key?(field.key) && !field.computed? && !field.link? && !field.value_type.system? && field.type != "attachment"
      end
      writer = Rows::Write.new(member)

      source.live_rows.ordered.each do |row|
        values = {}
        writable.each do |field|
          raw = field.value_type.read(row)
          next if raw.nil? || raw == false || (raw.is_a?(Array) && raw.empty?)

          values[key_map[field.key]] = raw.is_a?(Numeric) ? raw.to_s : raw
        end
        writer.create(copy, values)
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

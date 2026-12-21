# Reading a table's rows: filters, sorts, offset and limit, and the total.
# Access is decided once, for the table; rows are then read by parent_id.
#
# A filter is { "field" => key, "op" => operator, "value" => value }; a sort
# is { "field" => key, "direction" => "asc" | "desc" }. A field must be one of
# the table's own and an operator one its type declares; the SQL is built
# from those (Field::Type#filter_sql, #sort_sql), never from the request
# text, and values are bound. Rows with no value sort last either way; ties
# go by the table's own order (position, then id).
#
# #77: filters in the list all hold (and); an item may instead be a group,
# { "any" => [filter, ...] }, which holds when any of its filters does (or).
# Groups go one level deep, and every filter in them counts towards
# MAXIMUM_FILTERS, so a plain list means what it always has. A person
# filter may name "me": the member reading (for an agent, its person:
# #98), worked out when the rows are read, so one saved view shows each
# member their own rows; read with no member (a public link, a view's own
# check) it matches no row.
#
# Grouping (group_by: { "field" => key, "direction" => "asc" | "desc" }) puts
# rows in the order of the group field first, blanks last, and the result
# carries each group's value and count, at most MAXIMUM_GROUPS of them (the
# rest are counted together as one more). Views are checked when saved with
# #problems, which reads no row.
#
# M6: a member (or public link) may filter, sort or group by a field only
# if they may see its value (Computed::Sources: every table it is derived
# from); otherwise the request is refused with a sentence that does not
# name the other table. Asked without a reader (a view's own validation),
# only the fields and operators are checked.
#
# A date range (within: { "field" => key, "end_field" => key or nil,
# "from" => date or time, "to" => date or time }) keeps the rows a calendar
# shows from from up to (not including) to: those whose date is before to and
# whose date, or end date when it has one, is from or later. from and to are
# cast by each field's own type, so a date-only field takes the date as
# written and a field with a time compares instants.
class Rows::Query
  # The problems with a request, as sentences.
  class Invalid < StandardError
    attr_reader :problems

    def initialize(problems)
      @problems = problems
      super(problems.join(" "))
    end
  end

  MAXIMUM_LIMIT = 500
  MAXIMUM_OFFSET = 10_000_000
  MAXIMUM_FILTERS = 20
  MAXIMUM_SORTS = 5
  MAXIMUM_GROUPS = 1_000

  # The person filter value that names the member reading (#77).
  ME = "me"
  # A condition that holds for no row ("me" with no member reading).
  NOTHING = [ "0 = 1" ].freeze
  # A condition that holds for every row ("is not me" with no member reading).
  EVERYTHING = [ "1 = 1" ].freeze

  # groups: nil when not grouped; otherwise [{ value:, count:, start:, summaries?: }] in
  # order, and a last { more: true, count:, start: } past MAXIMUM_GROUPS.
  Result = Data.define(:rows, :total, :fields, :groups, :summaries) do
    def initialize(rows:, total:, fields:, groups:, summaries: nil)
      super
    end
  end

  # access: who is asking, when it is not a member (a public link).
  def initialize(table, member:, access: Access.new(member), filters: [], sorts: [], group_by: nil, within: nil, q: nil, offset: 0, limit: 100, summaries: nil)
    @table = table
    @member = member
    @access = access
    @filters = filters
    @sorts = sorts
    @group_by = group_by
    @within = within
    @q = q
    @offset = offset
    @limit = limit
    @summaries = summaries
  end

  # The sentences a request's filters, sorts and grouping would be refused
  # with (none: it is fine), without reading any row. For saving a view.
  def problems
    raise ArgumentError, "not a table" unless @table&.table?

    compile(@table.fields.to_a).last
  end

  # Raises Access::Denied for a member who may not view the table and
  # Invalid for a request it cannot answer.
  def result
    fields, rows, order, group, offset, limit = prepare(paged: true)
    summary_data = @summaries.nil? ? nil : Rows::Summary.new(rows, fields, @summaries, access: @access).call
    Result.new(rows: rows.reorder(Arel.sql(order)).offset(offset).limit(limit).to_a, total: rows.count, fields: fields,
      groups: (groups(rows, fields, *group) if group), summaries: summary_data)
  end

  # Only the summary totals (and per-group summaries when grouped), without
  # loading any row records. Used after single-cell edits to refresh footers.
  def summary_result
    fields, rows, _order, group, = prepare(paged: false)
    summary_data = Rows::Summary.new(rows, fields, @summaries || {}, access: @access).call
    group_data = group ? groups(rows, fields, *group) : nil
    Result.new(rows: [], total: rows.count, fields: fields, groups: group_data, summaries: summary_data)
  end

  # The ids of the rows at places in this order: ranges are [first, last]
  # places, counted from 0, as the grid's selection names them. At most
  # MAXIMUM_IDS ids. Raises like #result.
  MAXIMUM_IDS = 100_000

  def ids(ranges)
    runs(ranges).flatten.uniq.first(MAXIMUM_IDS)
  end

  # The ids at each range's places, one list per range (#94: Rows::Selection
  # checks each list's ends). Places are whole numbers from 0 to
  # MAXIMUM_OFFSET; more than MAXIMUM_RANGES ranges, or a range longer than
  # MAXIMUM_IDS, is refused with a sentence that says the limit.
  MAXIMUM_RANGES = 1_000

  def runs(ranges)
    ranges = Array(ranges)
    raise Invalid, [ "Select at most #{MAXIMUM_RANGES.to_fs(:delimited)} separate blocks of rows at a time." ] if ranges.size > MAXIMUM_RANGES

    _, rows, order, = prepare(paged: false)
    ordered = rows.reorder(Arel.sql(order))
    ranges.map do |first, last|
      first, last = Integer(first.to_s, 10), Integer(last.to_s, 10)
      raise ArgumentError unless [ first, last ].all? { it.between?(0, MAXIMUM_OFFSET) }
      next [] if last < first
      raise Invalid, [ "Select at most #{MAXIMUM_IDS.to_fs(:delimited)} rows at a time." ] if last - first + 1 > MAXIMUM_IDS

      ordered.offset(first).limit(last - first + 1).pluck(:id)
    rescue ArgumentError, TypeError
      raise Invalid, [ "Each range is a first and a last place, as whole numbers from 0 to #{MAXIMUM_OFFSET.to_fs(:delimited)}." ]
    end
  end

  private
    # [fields, the filtered rows, the ORDER BY, the grouping, offset, limit],
    # once Access says yes and every part of the request is understood.
    def prepare(paged:)
      raise ArgumentError, "not a table" unless @table&.table?
      raise Access::Denied, "#{@member&.name || "Nobody"} may not see #{@table.name}" unless @access.allow?(:view, @table)

      fields = @table.fields.to_a
      problems = []
      offset, limit = paging(problems) if paged
      (filters, order, group), query_problems = compile(fields)
      problems += query_problems
      range = range_condition(fields.index_by(&:key), problems)
      raise Invalid, problems.uniq if problems.any?

      rows = filters.reduce(@table.live_rows) { |scope, condition| scope.where(*condition) }
      rows = rows.where(*range) if range
      find = find_condition(fields)
      rows = rows.where(*find) if find
      order = ((group ? grouped_order(*group) : []) + order.flatten + [ "pages.position ASC", "pages.id ASC" ]).join(", ")
      [ fields, rows, order, group, offset, limit ]
    end

    # Inline "Find in this table" substring match across every readable field
    # the member may see (Computed::Sources), never leaking hidden tables.
    def find_condition(fields)
      term = @q.is_a?(String) ? @q.strip.first(200) : ""
      return nil if term.empty?

      clauses = []
      binds = []
      down = term.downcase
      sources = Computed::Sources.new(@access)
      fields.each do |field|
        next unless sources.allowed?(field)

        type = field.value_type
        case field.type
        when "text", "long_text", "url", "email", "phone", "number", "currency", "percent", "autonumber", "date"
          clauses << "instr(lower(CAST(#{type.sql} AS TEXT)), lower(?)) > 0"
          binds << term
        when "single_select"
          ids = type.choices.select { it["name"].downcase.include?(down) }.map { it["id"] }
          next if ids.empty?

          clauses << "#{type.sql} IN (#{Array.new(ids.size, '?').join(', ')})"
          binds.concat(ids)
        when "multi_select"
          ids = type.choices.select { it["name"].downcase.include?(down) }.map { it["id"] }
          next if ids.empty?

          clauses << "EXISTS (SELECT 1 FROM json_each(#{type.sql}) WHERE value IN (#{Array.new(ids.size, '?').join(', ')}))"
          binds.concat(ids)
        when "person"
          ids = Member.where("instr(lower(name), lower(?)) > 0", term).pluck(:id)
          next if ids.empty?

          clauses << "#{type.sql} IN (#{Array.new(ids.size, '?').join(', ')})"
          binds.concat(ids)
        when "formula"
          next unless type.result_type.in?(%i[text number date datetime])

          clauses << "instr(lower(CAST(#{type.sql} AS TEXT)), lower(?)) > 0"
          binds << term
        end
      end
      clauses.any? ? [ "(#{clauses.join(' OR ')})", *binds ] : NOTHING
    end

    # [[filter conditions, sort fragments, [group field, direction] or nil], problems]
    def compile(fields)
      by_key = fields.index_by(&:key)
      problems = []
      filters = filter_list(by_key, problems)
      order = list(@sorts, "Sorts", MAXIMUM_SORTS, problems).filter_map { sort(it, by_key, problems) }
      group = grouping(by_key, problems)
      [ [ filters, order, group ], problems ]
    end

    def grouping(by_key, problems)
      return if @group_by.blank?
      unless @group_by.is_a?(Hash)
        problems << "A grouping is an object with a field and a direction."
        return
      end

      given = @group_by.transform_keys(&:to_s)
      field = field_for(given, by_key, problems) or return
      return unless usable?(field, "group by", problems)
      direction = given.fetch("direction", "asc").to_s.downcase
      problems << "Rows cannot be grouped by #{field.name}." unless field.value_type.sortable?
      problems << "A grouping goes \"asc\" or \"desc\", not #{direction.truncate(40).inspect}." unless direction.in?(%w[asc desc])
      [ field, direction == "desc" ? "DESC" : "ASC" ] if field.value_type.sortable? && direction.in?(%w[asc desc])
    end

    # Rows in group order, blanks last; the value itself breaks ties so that
    # values sorting alike (Lead and lead) still form groups of their own.
    def grouped_order(field, direction)
      type = field.value_type
      [ "(#{type.sql}) IS NULL", "#{type.sort_sql} #{direction}", "#{type.sql} #{direction}" ]
    end

    # Each group's value (read from one of its rows, as the grid reads
    # values) and count, in the rows' order.
    def groups(rows, fields, field, direction)
      type = field.value_type
      order_sql = grouped_order(field, direction).join(", ")
      counts = rows.reorder(Arel.sql(order_sql)).group(Arel.sql(type.group_sql))
        .limit(MAXIMUM_GROUPS + 1).pluck(Arel.sql("MIN(pages.id)"), Arel.sql("COUNT(*)"))
      shown = counts.first(MAXIMUM_GROUPS)
      group_summaries = @summaries.nil? ? nil : Rows::Summary.new(rows, fields, @summaries, access: @access).by_group(field, order_sql, limit: MAXIMUM_GROUPS)
      samples = Page.where(id: shown.map(&:first)).select(:id, :kind, :vals, :created_at, :updated_at).index_by(&:id)
      start = 0
      list = shown.each_with_index.map do |(id, count), index|
        entry = { value: type.json(type.read(samples.fetch(id))), count: count, start: start }
        entry[:summaries] = group_summaries[index] if group_summaries && group_summaries[index]
        start += count
        entry
      end
      list << { more: true, count: rows.count - start, start: start } if counts.size > MAXIMUM_GROUPS
      list
    end

    # [sql, *values] for the date range, or nil when there is none.
    def range_condition(by_key, problems)
      return if @within.nil?

      given = @within.to_h.transform_keys(&:to_s)
      start = date_field(given["field"], by_key, problems) or return
      finish = date_field(given["end_field"], by_key, problems) if given["end_field"].present?
      return unless usable?(start, "place rows by", problems) && (finish.nil? || usable?(finish, "place rows by", problems))

      from, to = range_ends(start, given, problems)
      end_from, = range_ends(finish, given, problems) if finish
      return if problems.any?

      later = finish ? "(#{start.value_type.sql} >= ? OR (#{finish.value_type.sql} IS NOT NULL AND #{finish.value_type.sql} >= ?))" : "#{start.value_type.sql} >= ?"
      [ "#{start.value_type.sql} < ? AND #{later}", to, from, *([ end_from ] if finish) ]
    end

    # A date field, or a formula that works out a date (View.dated_by?).
    def date_field(key, by_key, problems)
      field = by_key[key.to_s]
      problems << "A date range needs a date field of this table." unless field && View.dated_by?(field)
      field if field && View.dated_by?(field)
    end

    # The range's from and to as field stores its values (a formula's as
    # the date type it shows its values as).
    def range_ends(field, given, problems)
      type = field.computed? ? field.value_type.shown_as : field.value_type
      ends = given.values_at("from", "to").map { type.cast(it) }
      problems << "A date range needs a from and a to." if ends.any?(&:nil?)
      ends
    rescue Field::Type::Invalid
      problems << "A date range's from and to are dates, like 2026-11-29, or times, like 2026-11-29T14:02:00-05:00."
      [ nil, nil ]
    end

    def paging(problems)
      offset = whole(@offset)
      limit = whole(@limit)
      problems << "The offset must be a whole number from 0 to #{MAXIMUM_OFFSET}." unless offset&.between?(0, MAXIMUM_OFFSET)
      problems << "The limit must be a whole number from 1 to #{MAXIMUM_LIMIT}." unless limit&.between?(1, MAXIMUM_LIMIT)
      [ offset, limit ]
    end

    def whole(value)
      Integer(value.to_s, 10)
    rescue ArgumentError
      nil
    end

    def list(given, name, maximum, problems)
      given = [] if given.nil?
      unless given.is_a?(Array) && given.all? { it.is_a?(Hash) }
        problems << "#{name} must be a list of objects."
        return []
      end
      problems << "#{name}: at most #{maximum}." if given.size > maximum
      given.first(maximum).map { it.transform_keys(&:to_s) }
    end

    # Whether this reader may use field's value; if not, says so once.
    def usable?(field, doing, problems)
      return true if @member.nil? && @access.link.nil?

      @sources ||= Computed::Sources.new(@access)
      return true if @sources.allowed?(field)

      sentence = Computed::Sources.refusal(doing, field)
      problems << sentence unless problems.include?(sentence)
      false
    end

    def field_for(given, by_key, problems)
      field = by_key[given["field"].to_s]
      problems << "This table has no field #{given["field"].to_s.truncate(40).inspect}." unless field
      field
    end

    # Each item's condition: a filter's, or a group's filters joined by OR.
    def filter_list(by_key, problems)
      items = list(@filters, "Filters", MAXIMUM_FILTERS, problems)
      count = items.sum { group?(it) && it["any"].is_a?(Array) ? it["any"].size : 1 }
      too_many = "Filters: at most #{MAXIMUM_FILTERS}."
      problems << too_many if count > MAXIMUM_FILTERS && !problems.include?(too_many)
      items.filter_map { group?(it) ? any_of(it, by_key, problems) : filter(it, by_key, problems) }
    end

    def group?(item) = item.key?("any")

    def any_of(given, by_key, problems)
      members = given["any"]
      unless given.keys == [ "any" ] && members.is_a?(Array) && members.any? && members.all? { it.is_a?(Hash) && !it.transform_keys(&:to_s).key?("any") }
        problems << %(A group of filters is {"any": [filters]}: one filter or more, and no group inside another.)
        return
      end

      conditions = members.first(MAXIMUM_FILTERS).map { filter(it.transform_keys(&:to_s), by_key, problems) }
      return if conditions.any?(&:nil?)

      [ "(#{conditions.map { "(#{it.first})" }.join(" OR ")})", *conditions.flat_map { it.drop(1) } ]
    end

    def filter(given, by_key, problems)
      field = field_for(given, by_key, problems) or return
      return unless usable?(field, "filter by", problems)
      type = field.value_type
      op = given["op"].to_s
      unless type.operators.include?(op)
        problems << "#{field.name} cannot be filtered with #{op.truncate(40).inspect}. It takes: #{type.operators.join(", ")}."
        return
      end
      value = given["value"]
      if field.type == "person" && op.in?(%w[is is_not is_any_of]) && names_me?(value)
        value = as_me(value)
        return (op == "is_not" ? EVERYTHING : NOTHING) if value.nil? # nobody reading: no row is "mine"
      end
      type.filter_sql(op, value)
    rescue Field::Type::Invalid => invalid
      problems << invalid.message
      nil
    end

    def names_me?(value) = Array(value).any? { me?(it) }

    def me?(value) = value.is_a?(String) && value.strip.casecmp?(ME)

    # A person filter's value with "me" as the reader's id; nil when there
    # is no reader to be "me" and nothing else is named. For an agent, "me"
    # is the person it works for (#98); an agent with no owner is itself.
    def as_me(value)
      reader = @member || @access.member
      reader = (reader.agent? && reader.owner || reader).id if reader
      return (reader if me?(value)) unless value.is_a?(Array)

      list = value.filter_map { me?(it) ? reader : it }
      list.presence
    end

    def sort(given, by_key, problems)
      field = field_for(given, by_key, problems) or return
      return unless usable?(field, "sort by", problems)
      direction = given.fetch("direction", "asc").to_s.downcase
      problems << "#{field.name} cannot be sorted." unless field.value_type.sortable?
      problems << "A sort goes \"asc\" or \"desc\", not #{direction.truncate(40).inspect}." unless direction.in?(%w[asc desc])
      return unless field.value_type.sortable? && direction.in?(%w[asc desc])

      expression = field.value_type.sort_sql
      [ "(#{field.value_type.sql}) IS NULL", "#{expression} #{direction == "desc" ? "DESC" : "ASC"}" ]
    end
end

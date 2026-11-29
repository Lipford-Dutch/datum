# Reading a table's rows: filters, sorts, offset and limit, and the total.
# Access is decided once, for the table; rows are then read by parent_id.
#
# A filter is { "field" => key, "op" => operator, "value" => value }; a sort
# is { "field" => key, "direction" => "asc" | "desc" }. A field must be one of
# the table's own and an operator one its type declares; the SQL is built
# from those (Field::Type#filter_sql, #sort_sql), never from the request
# text, and values are bound. Rows with no value sort last either way; ties
# go by the table's own order (position, then id).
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

  Result = Data.define(:rows, :total, :fields)

  # access: who is asking, when it is not a member (a public link).
  def initialize(table, member:, access: Access.new(member), filters: [], sorts: [], offset: 0, limit: 100)
    @table = table
    @member = member
    @access = access
    @filters = filters
    @sorts = sorts
    @offset = offset
    @limit = limit
  end

  # Raises Access::Denied for a member who may not view the table and
  # Invalid for a request it cannot answer.
  def result
    raise ArgumentError, "not a table" unless @table&.table?
    raise Access::Denied, "#{@member&.name || "Nobody"} may not see #{@table.name}" unless @access.allow?(:view, @table)

    rows = @table.live_rows

    fields = @table.fields.to_a
    by_key = fields.index_by(&:key)
    problems = []
    offset, limit = paging(problems)
    filters = list(@filters, "Filters", MAXIMUM_FILTERS, problems).filter_map { filter(it, by_key, problems) }
    order = list(@sorts, "Sorts", MAXIMUM_SORTS, problems).filter_map { sort(it, by_key, problems) }
    raise Invalid, problems if problems.any?

    rows = filters.reduce(rows) { |scope, condition| scope.where(*condition) }
    order = (order.flatten + [ "pages.position ASC", "pages.id ASC" ]).join(", ")
    Result.new(rows: rows.reorder(Arel.sql(order)).offset(offset).limit(limit).to_a, total: rows.count, fields: fields)
  end

  private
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

    def field_for(given, by_key, problems)
      field = by_key[given["field"].to_s]
      problems << "This table has no field #{given["field"].to_s.truncate(40).inspect}." unless field
      field
    end

    def filter(given, by_key, problems)
      field = field_for(given, by_key, problems) or return
      type = field.value_type
      op = given["op"].to_s
      unless type.operators.include?(op)
        problems << "#{field.name} cannot be filtered with #{op.truncate(40).inspect}. It takes: #{type.operators.join(", ")}."
        return
      end
      type.filter_sql(op, given["value"])
    rescue Field::Type::Invalid => invalid
      problems << invalid.message
      nil
    end

    def sort(given, by_key, problems)
      field = field_for(given, by_key, problems) or return
      direction = given.fetch("direction", "asc").to_s.downcase
      problems << "#{field.name} cannot be sorted." unless field.value_type.sortable?
      problems << "A sort goes \"asc\" or \"desc\", not #{direction.truncate(40).inspect}." unless direction.in?(%w[asc desc])
      return unless field.value_type.sortable? && direction.in?(%w[asc desc])

      expression = field.value_type.sort_sql
      [ "(#{field.value_type.sql}) IS NULL", "#{expression} #{direction == "desc" ? "DESC" : "ASC"}" ]
    end
end

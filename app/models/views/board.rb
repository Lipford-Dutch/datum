# Reading a board: its columns (one per choice of the view's single select
# field, in the field's order, and View::NO_VALUE last) with how many rows
# each holds, and the cards of one column a page at a time. Everything goes
# through Rows::Query, so the view's filters and sorts apply and Access is
# asked for the table. Each column sends at most PAGE cards per request, so
# a board of 10,000 rows sends a bounded number however they fall.
class Views::Board
  PAGE = 50

  Column = Data.define(:id, :name, :color, :count, :hidden, :collapsed) # color: nil for NO_VALUE

  attr_reader :view, :field

  # access: who is reading, when it is not a member (a view's public link).
  def initialize(view, member, filters: view.filters, sorts: view.sorts, access: Access.new(member))
    raise ArgumentError, "not a board" unless view.board?

    @view = view
    @member = member
    @access = access
    @field = view.group_field
    @filters = filters
    @sorts = sorts
  end

  # Every column, hidden and collapsed ones included, with its count.
  # Empty while the board has no field to group by.
  def columns
    return [] unless field

    counts = query(group_by: { "field" => field.key, "direction" => "asc" }, limit: 1).groups
      .reject { it[:more] }.to_h { [ it[:value] || View::NO_VALUE, it[:count] ] }
    choices = field.value_type.choices.map { [ it["id"], it["name"], it["color"] ] } + [ [ View::NO_VALUE, "No value", nil ] ]
    choices.map do |id, name, color|
      Column.new(id: id, name: name, color: color, count: counts.fetch(id, 0), hidden: id.in?(view.hidden_columns), collapsed: id.in?(view.collapsed_columns))
    end
  end

  # A column's cards from offset (at most PAGE), in the view's sorts or
  # else the table's order: a Rows::Query::Result.
  # column, offset and limit are as sent: text, or refused with a sentence.
  def cards(column, offset: 0, limit: PAGE)
    raise Rows::Query::Invalid, [ "This board has no field to group by." ] unless field
    raise Rows::Query::Invalid, [ "A column is one choice id, or #{View::NO_VALUE}." ] unless column.is_a?(String)
    raise Rows::Query::Invalid, [ "The limit must be a whole number from 1 to #{PAGE}." ] unless whole(limit)&.between?(1, PAGE)

    filters = @filters.is_a?(Array) ? @filters + [ column_filter(column) ] : @filters
    query(filters: filters, offset: offset, limit: whole(limit))
  end

  private
    def query(filters: @filters, group_by: nil, offset: 0, limit: PAGE)
      Rows::Query.new(view.table, member: @member, access: @access, filters: filters, sorts: @sorts, group_by: group_by, offset: offset, limit: limit).result
    end

    def whole(value)
      Integer(value.to_s, 10) if value.is_a?(String) || value.is_a?(Integer)
    rescue ArgumentError
      nil
    end

    def column_filter(column)
      column = column.to_s
      return { "field" => field.key, "op" => "is_empty" } if column == View::NO_VALUE
      raise Rows::Query::Invalid, [ "That choice of #{field.name} was deleted. Choose another." ] unless field.value_type.choices.any? { it["id"] == column }

      { "field" => field.key, "op" => "is", "value" => column }
    end
end

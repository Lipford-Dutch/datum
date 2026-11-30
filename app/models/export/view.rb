# A view as CSV (M13): its rows in its order with its filters (Rows::Query
# reads them as the grid does, so a member gets only what they may see), its
# visible fields in its order, each value as text by its field type
# (Computed::Reading#export_text, which shows a value from a table the member
# may not view only as a count). Written a block of rows at a time, so a
# table of 10,000 rows never sits in memory at once.
class Export::View
  BLOCK = 500

  # Raises Access::Denied when the member may not view the table, and
  # Rows::Query::Invalid when the view filters or sorts by a field they may not use.
  def initialize(member, view)
    @member = member
    @view = view
    @table = view.table
    @access = Access.new(member)
    @ids = Rows::Query.new(@table, member: member, access: @access, **query).ids([ [ 0, Rows::Query::MAXIMUM_IDS - 1 ] ])
  end

  def filename
    name = "#{@table.name} - #{@view.name}".gsub(/[^\p{L}\p{N} ._-]/, "").squish.first(150)
    "#{name.presence || "export"}.csv"
  end

  # The view's visible fields, left to right, the primary field first. A
  # grid: the view's order, then any field it does not name yet, less the
  # hidden ones. A board (M7): its column's field, then the fields shown on
  # its cards. A calendar: its date fields, then the fields on its entries.
  def fields
    @fields ||= begin
      all = @table.fields.to_a
      by_key = all.index_by(&:key)
      shown =
        if @view.board? then [ @view.group_field, *@view.card_fields.filter_map { by_key[it] } ]
        elsif @view.calendar? then [ @view.start_field, @view.end_field, *@view.card_fields.filter_map { by_key[it] } ]
        else (@view.field_order.filter_map { by_key[it] } + all.reject { it.key.in?(@view.field_order) }).reject { it.key.in?(@view.hidden_fields) }
        end
      [ all.find(&:primary?), *shown.compact.reject(&:primary?) ].uniq
    end
  end

  private
    # The rows as the view shows them. A board: by its column, in the field's
    # order (no value last), then its sorts, without its hidden columns. A
    # calendar: by its date, undated rows last, then its sorts.
    def query
      settings = { filters: @view.filters, sorts: @view.sorts, group_by: @view.group_by }
      if @view.board? && (field = @view.group_field)
        settings[:group_by] = { "field" => field.key, "direction" => "asc" }
        hidden = @view.hidden_columns - [ View::NO_VALUE ]
        settings[:filters] += [ { "field" => field.key, "op" => "is_none_of", "value" => hidden } ] if hidden.any?
        settings[:filters] += [ { "field" => field.key, "op" => "is_not_empty" } ] if @view.hidden_columns.include?(View::NO_VALUE)
      elsif @view.calendar? && (field = @view.start_field)
        settings[:sorts] = ([ { "field" => field.key, "direction" => "asc" } ] + @view.sorts.reject { it["field"].to_s == field.key }).first(Rows::Query::MAXIMUM_SORTS)
        settings[:group_by] = nil
      end
      settings
    end

  public

  # Yields the file's lines: the byte order mark and the field names, then a line per row.
  def each
    yield Export::Csv::BOM + Export::Csv.line(fields.map(&:name))
    @ids.each_slice(BLOCK) do |ids|
      rows = Page.where(id: ids).in_order_of(:id, ids).to_a
      reading = Computed::Reading.new(@table, fields, rows, @access, shown: Computed::Reading::ALL)
      rows.each { |row| yield Export::Csv.line(fields.map { reading.export_text(it, row) }) }
    end
  end
end

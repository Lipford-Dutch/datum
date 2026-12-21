# Reading a calendar: the rows whose date falls in a range (the days on
# screen), spanning to their end date when the view has an end field, and
# the rows with no date, which the calendar lists beside the month. Both go
# through Rows::Query, so the view's filters apply and Access is asked for
# the table; only the range's rows are read.
class Views::Calendar
  PAGE = 500 # rows in range per request; the calendar asks for the next page
  UNDATED_PAGE = 50

  attr_reader :view, :field

  # access: who is reading, when it is not a member (a view's public link).
  def initialize(view, member, filters: view.filters, sorts: view.sorts, access: Access.new(member))
    raise ArgumentError, "not a calendar" unless view.calendar?

    @view = view
    @member = member
    @access = access
    @field = view.start_field
    @filters = filters
    @sorts = sorts
  end

  # Rows dated from from up to (not including) to, earliest first. With
  # neither given, this month on the workspace's clock. limit: fewer than PAGE (M14: a day's
  # list reads 50 at a time); anything else is PAGE.
  def rows(from:, to:, offset: 0, limit: nil)
    need_field!
    from, to = Clock.today.beginning_of_month.iso8601, Clock.today.next_month.beginning_of_month.iso8601 if from.blank? && to.blank?
    within = { "field" => field.key, "end_field" => view.end_field&.key, "from" => from, "to" => to }
    query(filters: @filters, within: within, offset: offset, limit: page_size(limit))
  end

  # Rows with no date, in the view's order.
  def undated(offset: 0)
    need_field!
    filters = @filters.is_a?(Array) ? @filters + [ { "field" => field.key, "op" => "is_empty" } ] : @filters
    query(filters: filters, sorts: @sorts, offset: offset, limit: UNDATED_PAGE)
  end

  private
    # A list or an object goes on to Rows::Query, which refuses it with a sentence.
    def page_size(limit)
      return PAGE if limit.nil?
      return limit unless limit.is_a?(String) || limit.is_a?(Integer)

      size = Integer(limit.to_s, exception: false)
      size&.between?(1, PAGE) ? size : PAGE
    end

    # A date field this member may use (M6's rule), or the sentence in place of rows.
    def need_field!
      raise Rows::Query::Invalid, [ "This calendar has no date field to place rows by." ] unless field

      sources = Computed::Sources.new(@access)
      [ field, view.end_field ].compact.each do |used|
        raise Rows::Query::Invalid, [ Computed::Sources.refusal("place rows by", used) ] unless sources.allowed?(used)
      end
    end

    def query(filters:, sorts: default_sorts, within: nil, offset: 0, limit: PAGE)
      Rows::Query.new(view.table, member: @member, access: @access, filters: filters, sorts: sorts, within: within, offset: offset, limit: limit).result
    end

    def default_sorts
      return @sorts unless @sorts.is_a?(Array)

      ([ { "field" => field.key, "direction" => "asc" } ] + @sorts.reject { it.is_a?(Hash) && it["field"].to_s == field.key }).first(Rows::Query::MAXIMUM_SORTS)
    end
end

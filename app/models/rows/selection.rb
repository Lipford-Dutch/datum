# The rows a grid's selection names (#94), for clearing, bulk editing and
# trashing. Rows the grid has loaded come as their ids: those are the rows
# the person sees, even after an edit has taken one out of the view's filter
# or order. Only rows it has not loaded (a selection made with Ctrl+A over
# thousands of rows) come as places, ranges of [first, last, first_id,
# last_id]: the places are read as the grid read them (the view, its filters
# and sorts as the grid has them), and when the rows at
# the first and last place are not the ids the grid expects there, or the
# view has more or fewer rows now than the total the grid read (#125), the
# selection is stale and refused (Stale) before anything changes. A row out
# and another in between a run's ends keep all three: the grid refuses that
# itself when it has heard of it (grid/clipboard.js, selection()).
#
# The ids are worked out once, when the member confirms, and those are the
# rows acted on, even by a BulkTask that runs later.
class Rows::Selection
  class Stale < StandardError
    def initialize(msg = "These rows have changed. Refresh and select again.")
      super
    end
  end

  # view: the view the places are counted in (needed only with ranges);
  # total: how many rows the grid read in it, checked when sent.
  def initialize(member, table, row_ids: nil, ranges: nil, view: nil, filters: nil, sorts: nil, total: nil)
    @member = member
    @table = table
    @row_ids = row_ids
    @ranges = ranges
    @view = view
    @filters = filters
    @sorts = sorts
    @total = total
  end

  # The live rows' ids, in the order selected. A selection of more than
  # Rows::Query::MAXIMUM_IDS rows is refused, never cut short. Raises Stale,
  # Access::Denied or Rows::Query::Invalid.
  def ids
    (named + placed).uniq.tap { too_many! if it.size > Rows::Query::MAXIMUM_IDS }
  end

  private
    # The ids sent, kept to the live rows of the table the member may see.
    def named
      raw = Array(@row_ids).filter_map { Integer(it.to_s, 10) rescue nil }.uniq
      return [] if raw.empty?
      too_many! if raw.size > Rows::Query::MAXIMUM_IDS

      live = Access.new(@member).rows_of(@table).where(id: raw).pluck(:id).to_set
      raw.select { live.include?(it) }
    end

    def placed
      ranges = Array(@ranges)
      return [] if ranges.empty?
      raise Rows::Query::Invalid, [ "Choose the view the rows are in." ] unless @view
      raise Stale unless ranges.all? { it.is_a?(Array) && it.size == 4 && it[2].present? && it[3].present? }

      query = Rows::Query.new(@table, member: @member, filters: @filters || @view.filters, sorts: @sorts || @view.sorts,
        group_by: @view.group_by)
      raise Stale unless @total.nil? || @total.to_s == query.total.to_s
      query.runs(ranges.map { it.first(2) }).zip(ranges).flat_map do |found, (first, last, first_id, last_id)|
        # Fewer rows than places, or others at the ends: the rows have moved.
        raise Stale unless found.size == Integer(last.to_s, 10) - Integer(first.to_s, 10) + 1
        raise Stale unless found.first.to_s == first_id.to_s && found.last.to_s == last_id.to_s

        found
      end
    end

    def too_many!
      raise Rows::Query::Invalid, [ "Select at most #{Rows::Query::MAXIMUM_IDS.to_fs(:delimited)} rows at a time." ]
    end
end

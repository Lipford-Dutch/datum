# Clearing a selection of a view's grid: the rows at the selected places in
# the view's order (its filters, sorts and grouping, read as Rows::Query
# reads them), in the selected fields, through Rows::Write#clear a chunk at a
# time. The selection is what counts, not what the browser has loaded. More
# than INLINE rows run in ClearCellsJob, which reports progress on the
# table's stream.
class Rows::Clear
  INLINE = 500

  attr_reader :member, :view

  def initialize(member, view)
    @member = member
    @view = view
  end

  def table = view.table

  # The ids of the rows at ranges ([first, last] places). Raises
  # Access::Denied or Rows::Query::Invalid.
  def ids(ranges)
    Rows::Query.new(table, member: member, filters: view.filters, sorts: view.sorts, group_by: view.group_by).ids(ranges)
  end

  # Clears keys in the rows named by ids; yields the rows done so far.
  # Answers how many values were cleared.
  def call(ids, keys, &progress)
    Rows::Write.new(member).clear(table, ids, Array(keys).map(&:to_s), &progress)
  end
end

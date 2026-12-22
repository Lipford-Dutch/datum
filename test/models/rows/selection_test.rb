require "test_helper"

# #94: how a grid's selection becomes rows. Loaded rows by id; places only
# with the ids expected at their ends, in the view's order (#101: Find does
# not change it).
class Rows::SelectionTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @editor = members(:editor)
    writer = Rows::Write.new(members(:owner))
    @shed, @proposal, @second = [ "Shed", "Write the proposal", "Send the proposal" ].map do |name|
      writer.create(@jobs.table, @jobs.name.key => name, @jobs.status.key => "Open").row
    end
    @view = @jobs.table.default_view
  end

  def ids(**selection)
    Rows::Selection.new(@editor, @jobs.table, view: @view, **selection).ids
  end

  test "ids keep the order selected and only the table's live rows" do
    other = create_jobs_table(title: "Other").roof
    Rows::Write.new(members(:owner)).trash(@shed)
    assert_equal [ @second.id, @jobs.roof.id ], ids(row_ids: [ @second.id, @shed.id, other.id, "x", @jobs.roof.id ])
  end

  test "places are read in the view's order, after the ids" do
    # Roof, Fence, Shed, Write the proposal, Send the proposal.
    assert_equal [ @jobs.roof.id, @proposal.id, @second.id ], ids(ranges: [ [ 3, 4, @proposal.id, @second.id ] ], row_ids: [ @jobs.roof.id ])
    assert_raises(Rows::Selection::Stale) { ids(ranges: [ [ 0, 1, @proposal.id, @second.id ] ]) }
  end

  test "after a row leaves the filter its places are stale, its id is not" do
    open = [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => "Done" })
    # The grid still shows Roof, Shed, Write the proposal, Send the proposal.
    assert_raises(Rows::Selection::Stale) { ids(filters: open, ranges: [ [ 1, 2, @shed.id, @proposal.id ] ]) }
    assert_equal [ @shed.id, @proposal.id ], ids(filters: open, ranges: [ [ 0, 1, @shed.id, @proposal.id ] ])
    assert_equal [ @jobs.roof.id, @shed.id ], ids(filters: open, row_ids: [ @jobs.roof.id, @shed.id ])
  end

  test "places past the last row, or with no ids at their ends, are stale" do
    assert_raises(Rows::Selection::Stale) { ids(ranges: [ [ 5, 9, @second.id, @second.id ] ]) }
    assert_raises(Rows::Selection::Stale) { ids(ranges: [ [ 0, 1 ] ]) }
    assert_raises(Rows::Query::Invalid) { Rows::Selection.new(@editor, @jobs.table, ranges: [ [ 0, 1, 1, 2 ] ]).ids }
  end

  test "a run is stale when only its first end differs, or when it finds fewer rows than its places" do
    # Places 0 and 1 are Roof and Fence.
    assert_raises(Rows::Selection::Stale) { ids(ranges: [ [ 0, 1, @shed.id, @jobs.fence.id ] ]) }
    assert_raises(Rows::Selection::Stale) { ids(ranges: [ [ 3, 50, @proposal.id, @second.id ] ]) }
    assert_equal [ @proposal.id, @second.id ], ids(ranges: [ [ 3, 4, @proposal.id, @second.id ] ])
  end

  test "places outside whole numbers from 0 to the offset limit, and too many runs or rows, are refused with the limit" do
    [ [ 10**20, 10**20 ], [ -1, 0 ], [ 0, Rows::Query::MAXIMUM_OFFSET + 1 ] ].each do |first, last|
      error = assert_raises(Rows::Query::Invalid) { ids(ranges: [ [ first, last, @shed.id, @shed.id ] ]) }
      assert_equal [ "Each range is a first and a last place, as whole numbers from 0 to 10,000,000." ], error.problems
    end
    error = assert_raises(Rows::Query::Invalid) { ids(ranges: Array.new(1_001) { [ 0, 0, @jobs.roof.id, @jobs.roof.id ] }) }
    assert_equal [ "Select at most 1,000 separate blocks of rows at a time." ], error.problems
    error = assert_raises(Rows::Query::Invalid) { ids(row_ids: (1..100_001).to_a) }
    assert_equal [ "Select at most 100,000 rows at a time." ], error.problems
  end

  test "places are stale when the view has more or fewer rows than the grid read, even with the same rows at their ends" do
    by_name = [ { "field" => @jobs.name.key, "direction" => "asc" } ]
    # Fence, Roof, Send the proposal, Shed, Write the proposal: the grid read 5.
    assert_equal [ @jobs.fence.id ], ids(sorts: by_name, total: 5, ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ])
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gate") # lands at place 1, past the run
    assert_raises(Rows::Selection::Stale) { ids(sorts: by_name, total: 5, ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ]) }
    assert_equal [ @jobs.fence.id ], ids(sorts: by_name, total: 6, ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ])
    assert_raises(Rows::Selection::Stale) { ids(sorts: by_name, total: "x", ranges: [ [ 0, 0, @jobs.fence.id, @jobs.fence.id ] ]) }
  end

  test "a row out and a row in between a run's ends keep its count, ends and total: the server cannot tell, the grid refuses it" do
    open = [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]
    by_name = [ { "field" => @jobs.name.key, "direction" => "asc" } ]
    writer = Rows::Write.new(members(:owner))
    newcomer = writer.create(@jobs.table, @jobs.name.key => "Sh new", @jobs.status.key => "Done").row
    # The grid read Roof, Send the proposal, Shed, Write the proposal.
    writer.update(@second, { @jobs.status.key => "Done" })
    writer.update(newcomer, { @jobs.status.key => "Open" })
    assert_includes ids(filters: open, sorts: by_name, total: 4, ranges: [ [ 0, 3, @jobs.roof.id, @proposal.id ] ]), newcomer.id,
      "this one case is not caught on the server: docs/guide/grid.md says so"
  end
end

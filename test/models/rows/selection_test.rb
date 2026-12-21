require "test_helper"

# #94: how a grid's selection becomes rows. Loaded rows by id; places only
# with the ids expected at their ends, read with the find term.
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

  test "places are read under the find term, after the ids" do
    assert_equal [ @jobs.roof.id, @proposal.id, @second.id ], ids(q: "proposal", ranges: [ [ 0, 1, @proposal.id, @second.id ] ], row_ids: [ @jobs.roof.id ])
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
end

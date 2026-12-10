require "test_helper"

# Tables and rows in the tree: where they may sit, how access and the trash
# treat them, and that the sidebar's lists never hold rows.
class PageTableTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table(parent: pages(:handbook))
    @owner = members(:owner)
  end

  test "a row goes in a table and nothing else does; nothing goes in a row" do
    [
      -> { Page.add(parent: @jobs.table, created_by: @owner) },
      -> { Page.add_table(parent: @jobs.table, created_by: @owner) },
      -> { Page.add(parent: @jobs.roof, created_by: @owner) },
      -> { Page.add_table(parent: @jobs.roof, created_by: @owner) }
    ].each { assert_raises(Page::Tree::InvalidMove, &it) }
  end

  test "a page's kind never changes once it exists" do
    assert_raises(ActiveRecord::ReadonlyAttributeError) { pages(:handbook).kind = "table" }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { @jobs.table.update(kind: "page") }
    assert_raises(ActiveRecord::ActiveRecordError) { @jobs.roof.update_columns(kind: "page") }
    assert_equal [ "page", "table", "row" ], [ pages(:handbook), @jobs.table, @jobs.roof ].map { it.reload.kind }
  end

  test "a table comes only from add_table and a row only from the write path" do
    assert_raises(ArgumentError) { Page.add(parent: pages(:handbook), created_by: @owner, kind: "row") }
    assert_raises(ArgumentError) { Page.add(created_by: @owner, kind: "table") }
    assert_raises(NoMethodError) { Page.place("table", created_by: @owner, parent: nil, title: "") }
    error = assert_raises(ActiveRecord::RecordInvalid) { Page.create!(parent: @jobs.table, created_by: @owner, kind: "row") }
    assert_equal "A row is added through Rows::Write", error.record.errors.full_messages.sole
    error = assert_raises(ActiveRecord::RecordInvalid) { Page.create!(created_by: @owner, kind: "table") }
    assert_equal "A table is added with Page.add_table", error.record.errors.full_messages.sole

    table = Page.add_table(created_by: @owner, title: "Crews")
    assert_equal [ [ "Name" ], [ "All rows" ] ], [ table.fields.map(&:name), table.views.map(&:name) ]
  end

  test "pages and tables move between pages, never into a table or a row; a row never moves out of its table" do
    assert_raises(Page::Tree::InvalidMove) { pages(:projects).move_to(parent: @jobs.table) }
    assert_raises(Page::Tree::InvalidMove) { pages(:projects).move_to(parent: @jobs.roof) }
    assert_raises(Page::Tree::InvalidMove) { @jobs.roof.move_to(parent: pages(:projects)) }
    assert_raises(Page::Tree::InvalidMove) { @jobs.roof.move_to(parent: @jobs.table) }

    @jobs.table.move_to(parent: pages(:projects))
    assert_equal pages(:projects), @jobs.table.reload.parent
    assert_equal @jobs.table, @jobs.roof.reload.parent
  end

  test "a table keeps a level for its rows" do
    deep = (2..Page::Tree::MAX_DEPTH - 1).reduce(pages(:handbook)) { |parent, _| Page.add(parent: parent, created_by: @owner) } # depth 29
    assert_raises(Page::Tree::InvalidMove) { Page.add_table(parent: deep, created_by: @owner) }
    assert_raises(Page::Tree::InvalidMove) { @jobs.table.move_to(parent: deep) }
    assert Page.add_table(parent: deep.parent, created_by: @owner).table?
  end

  test "rows follow their table for access, and the sidebar's lists hold no rows" do
    viewer = Access.new(members(:viewer))
    assert viewer.allow?(:view, @jobs.roof)
    refute viewer.allow?(:edit, @jobs.roof)
    assert Access.new(members(:editor)).allow?(:edit, @jobs.roof)

    assert_equal [ @jobs.table ], viewer.children_of(pages(:handbook)).to_a
    assert_empty viewer.children_of(@jobs.table)
    assert_equal [ @jobs.roof, @jobs.fence ], viewer.rows_of(@jobs.table).ordered.to_a
    assert_empty viewer.rows_of(pages(:handbook))
    assert_empty viewer.visible.rows
    assert_includes viewer.visible, @jobs.table

    pages(:handbook).trash
    refute viewer.allow?(:view, @jobs.roof.reload)
    assert_empty viewer.rows_of(@jobs.table.reload)
  end

  test "a table goes to the trash and back with its rows; a row trashed on its own stays there" do
    Rows::Write.new(@owner).trash(@jobs.fence)
    @jobs.table.trash
    refute Page.where(id: @jobs.roof.id).merge(Page.trashed).exists?, "the rows are in the trash by being under it"
    assert_equal [ @jobs.fence.id, @jobs.table.id ].sort, Access.new(@owner).trashed.where(id: [ @jobs.table, @jobs.roof, @jobs.fence ]).pluck(:id).sort

    @jobs.table.restore
    assert_equal [ @jobs.roof ], @jobs.table.live_rows.to_a
  end

  test "deleting a table for good takes every row, trashed ones too, with their changes and files" do
    photos = add_field(@jobs.table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")
    Rows::Write.new(@owner).update(@jobs.roof, { photos.key => [ upload ] })
    Rows::Write.new(@owner).trash(@jobs.fence)
    rows = [ @jobs.roof.id, @jobs.fence.id ]

    @jobs.table.trash
    assert_difference -> { ActiveStorage::Blob.count }, -1 do
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { @jobs.table.reload.destroy_for_good }
    end
    assert_empty Page.where(id: rows + [ @jobs.table.id ])
    assert_empty Change.where(page_id: rows + [ @jobs.table.id ])
    assert_empty Field.where(table_id: @jobs.table.id)
  end

  test "a row trashed on its own is deleted for good when its time is up" do
    Rows::Write.new(@owner).trash(@jobs.fence)
    @jobs.fence.update_column(:trashed_at, 31.days.ago)
    assert_equal 0, Page.purge_expired
    refute Page.exists?(@jobs.fence.id)
    assert Page.exists?(@jobs.roof.id)
  end
end

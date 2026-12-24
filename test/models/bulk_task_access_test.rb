require "test_helper"

# A task asks before every chunk whether its member may still do the work, as
# things are then: not as they were when the task's job began.
class BulkTaskAccessTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ImportTestHelper

  CLOSINGS = {
    "its member is made a viewer" => ->(_table, member) { Member.find(member.id).change_role("viewer") },
    "its member is deactivated" => ->(_table, member) { Member.find(member.id).deactivate },
    "the table is restricted away from its member" => ->(table, _member) { Sharing.new(Member.find_by!(role: "owner"), Page.find(table.id)).restrict },
    "the table goes to the trash" => ->(table, _member) { Page.find(table.id).trash(by: Member.find_by!(role: "owner")) }
  }.freeze

  setup do
    @jobs = create_jobs_table
    @editor = members(:editor)
  end

  CLOSINGS.each do |what, close|
    test "a bulk edit does no further chunk once #{what}" do
      task = task_of("bulk_edit", rows, "field" => @jobs.price.key, "value" => "9")
      assert_stops(task, close) { prices }
    end

    test "clearing does no further chunk once #{what}" do
      Rows::Write.new(members(:owner)).bulk_update(@jobs.table, rows, @jobs.price.key, "5")
      task = task_of("clear", rows, "keys" => [ @jobs.price.key ])
      assert_stops(task, close) { prices }
    end

    test "a bulk trash does no further chunk once #{what}" do
      assert_stops(task_of("bulk_trash", rows), close) { Page.where(id: rows).where.not(trashed_at: nil).count }
    end

    test "a large link change does no further chunk once #{what}" do
      clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
      link = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => true })
      task = task_of("link", [ [ "add", clients.roof.id ], [ "add", clients.fence.id ] ], "row" => @jobs.roof.id, "key" => link.key)
      assert_stops(task, close) { Page.find(@jobs.roof.id).values[link.key] }
    end

    test "an import into a table does no further chunk once #{what}" do
      import = upload_import("Name\nShed\nGate\n", member: @editor, table: @jobs.table)
      import.start!
      assert_stops(BulkTask.find(import.bulk_task_id), close) { Page.rows.where(parent_id: @jobs.table.id).pluck(:title) }
    end
  end

  test "a copy does no further chunk once its member is made a viewer or deactivated" do
    [ CLOSINGS.values.first, CLOSINGS.values.second ].each do |close|
      starter = Member.create!(name: "Sam", email: "sam#{Member.count}@example.com", password: "correct horse battery", role: "editor")
      task = Tables::Duplicate.new(starter, @jobs.table).call(include_rows: true).task
      assert_stops(task, close) { task.table.live_rows.count }
    end
  end

  private
    def rows = [ @jobs.roof.id, @jobs.fence.id ]
    def prices = Page.where(id: rows).order(:id).map { it.values[@jobs.price.key] }

    def task_of(kind, items, options = {})
      BulkTask.create!(kind: kind, table: @jobs.table, member: @editor, items: items, total: items.size, options: options)
    end

    # One item a chunk, by one worker, as a job does them: the first is done,
    # then close; the second is refused and changes nothing (the block reads).
    def assert_stops(task, close)
      task = BulkTask.find(task.id)
      work = BulkTask::KINDS.fetch(task.kind).constantize.new(task)
      before = yield
      work.call(task.items.first(1))
      done = yield
      assert_not_equal before, done, "the first chunk does its work"

      close.call(@jobs.table, task.member)
      assert_raises(Access::Denied) { work.call(task.items.drop(1)) }
      assert_equal done, yield
    end
end

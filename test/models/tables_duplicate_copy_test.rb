require "test_helper"

# #96: a copy keeps the source's own restriction, copies its rows in the
# background without notifying anyone, and keeps its links and files.
class TablesDuplicateCopyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @second = Member.create!(name: "Sam Second", email: "sam@example.com", password: "correct horse battery", role: "editor")
  end

  test "a copy of a table restricted on itself is restricted to the same members, with or without rows" do
    Sharing.new(members(:owner), @jobs.table).restrict
    Sharing.new(members(:owner), @jobs.table).add(members(:editor), "edit")
    Sharing.new(members(:owner), @jobs.table).add(@second, "view")
    Sharing.new(members(:owner), @jobs.table).remove(@second)
    Sharing.new(members(:owner), @jobs.table).create_link

    [ false, true ].each do |rows|
      result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Copy #{rows}", include_rows: rows)
      assert result.ok?, result.problems.to_sentence
      perform_enqueued_jobs(only: BulkTaskJob)
      copy = result.table

      assert copy.reload.restricted?
      assert_equal 0, copy.shares.links.count, "the public link is not copied"
      assert_equal @jobs.table.shares.for_members.pluck(:member_id, :level).sort, copy.shares.for_members.pluck(:member_id, :level).sort
      assert Access.new(members(:editor)).allow?(:edit, copy)
      assert Access.new(members(:owner)).allow?(:view, copy)
      [ members(:viewer), @second ].each do |outsider|
        assert_not Access.new(outsider).allow?(:view, copy), "#{outsider.name} sees #{copy.title}"
        assert_raises(Access::Denied) { Rows::Query.new(copy, member: outsider).result } if rows
      end
    end
  end

  test "the public link of a table that is not restricted is never copied" do
    Sharing.new(members(:owner), @jobs.table).create_link

    copy = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Open copy").table
    assert_not copy.restricted?
    assert_equal 0, copy.shares.count
  end

  test "rows are copied by a task in the background, a chunk at a time, and the request answers at once" do
    result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Later", include_rows: true)
    assert result.ok?, result.problems.to_sentence
    task = result.task
    assert_equal [ "duplicate", 2, "queued" ], [ task.kind, task.total, task.state ]
    assert_equal 0, result.table.live_rows.count, "no rows in the request"

    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal [ "done", 2, 2 ], [ task.reload.state, task.done, task.count ]
    assert_equal %w[Roof Fence], result.table.live_rows.ordered.map(&:title)
    assert_equal "Copied 2 rows into Later.", task.message
  end

  test "a chunk done twice adds its rows once, and a stopped copy says how far it got" do
    result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Twice", include_rows: true)
    task = result.task
    work = Tables::Duplicate::Rows.new(task)
    assert_equal 2, work.call(task.items)
    assert_equal 0, work.call(task.items), "done again after a crash"
    assert_equal 2, result.table.live_rows.count

    task.update!(done: 1)
    task.stop
    assert_equal "The copy stopped after 1 of 2 rows.", task.reload.message
  end

  test "copying rows notifies nobody, though a person field names other members" do
    people = add_field(@jobs.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { people.key => members(:editor).id })
    Rows::Write.new(members(:owner)).update(@jobs.fence, { people.key => members(:viewer).id })

    assert_no_difference -> { Notification.count } do
      Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Quiet", include_rows: true)
      perform_enqueued_jobs(only: BulkTaskJob)
    end
    copy = Page.find_by!(title: "Quiet")
    assert_equal [ members(:editor).id, members(:viewer).id ], copy.live_rows.ordered.map { it.values[copy.fields.find_by!(name: "Lead").key] }
  end

  test "duplicating the sample's Tasks and adding the sample notify nobody" do
    travel_to Time.utc(2026, 11, 30, 15)
    assert_no_difference -> { Notification.count } do
      Demo.new(members(:owner)).build
    end
    tasks = Page.find_by!(title: "Tasks", kind: "table")
    assert tasks.live_rows.any? { it.values.values.include?(members(:editor).id) }, "the sample names Eddie on a task"

    assert_no_difference -> { Notification.count } do
      Tables::Duplicate.new(members(:owner), tasks).call(name: "Tasks copy", include_rows: true)
      perform_enqueued_jobs(only: BulkTaskJob)
    end
  end

  test "links to another table are kept as they are, and the lookups and rollups through them compute" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => false })
    add_field(@jobs.table, "Client price", "lookup", { "link" => client.key, "field" => clients.price.key })
    Rows::Write.new(members(:owner)).update(@jobs.roof, { client.key => [ clients.roof.id ] })

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Linked", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    copy = result.table
    copy_client = copy.fields.find_by!(name: "Client")
    copy_roof = copy.live_rows.ordered.first

    assert_equal [ clients.roof.id ], copy_roof.values[copy_client.key]
    assert_equal [ 1200 ], copy_roof.value(copy.fields.find_by!(name: "Client price"))
    partner = Field.find(copy_client.options["partner"])
    assert_equal clients.table.id, partner.table_id
    assert_equal [ copy_roof.id ], clients.roof.reload.values[partner.key], "the client shows the copied row from its side"
  end

  test "a table that links to itself comes out with the same link fields, pointing at the copied rows" do
    parent = add_field(@jobs.table, "Depends on", "link", { "table" => @jobs.table.id })
    Rows::Write.new(members(:owner)).update(@jobs.fence, { parent.key => [ @jobs.roof.id ] })
    links_before = @jobs.table.fields.where(type: "link").count

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Self", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    copy = result.table

    assert_equal links_before, copy.fields.where(type: "link").count
    assert_equal @jobs.table.fields.ordered.map(&:name), copy.fields.ordered.map(&:name)
    roof, fence = copy.live_rows.ordered.to_a
    depends = copy.fields.find_by!(name: "Depends on")
    from = copy.fields.find_by!(name: "Depends on (from)")
    assert_equal [ copy.id, copy.id ], [ depends.options["table"], from.options["table"] ]
    assert_equal [ roof.id ], fence.values[depends.key]
    assert_equal [ fence.id ], roof.values[from.key]
    assert_equal [ @jobs.roof.id ], @jobs.fence.reload.values[parent.key], "the source keeps its own links"
  end

  test "unticking copy links leaves out links to other tables and what reads through them, and says so" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    add_field(@jobs.table, "Client price", "lookup", { "link" => client.key, "field" => clients.price.key })
    duplicate = Tables::Duplicate.new(members(:owner), @jobs.table)
    assert_equal [ "Clients" ], duplicate.linked_tables.map(&:name)

    assert_no_difference -> { clients.table.fields.count } do
      result = duplicate.call(name: "Unlinked", include_rows: true, copy_links: false)
      assert result.ok?, result.problems.to_sentence
      assert_equal [ "Client", "Client price" ], result.left_out
      assert_equal [], result.table.fields.where(name: [ "Client", "Client price" ]).pluck(:name)
    end
  end

  test "files are copied by reference, and deleting the copy's row or the copy for good keeps the source's file" do
    photos = add_field(@jobs.table, "Photos", "attachment")
    file = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { photos.key => [ file ] })
    blob = @jobs.roof.reload.files.sole.blob

    copies = 2.times.map do |i|
      Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Files #{i}", include_rows: true).table.tap { perform_enqueued_jobs(only: BulkTaskJob) }
    end
    copies.each do |copy|
      copy_roof = copy.live_rows.ordered.first
      assert_equal [ blob.id ], copy_roof.files.map(&:blob_id), "the same stored file"
      assert_equal [ blob.signed_id ], copy_roof.values[copy.fields.find_by!(name: "Photos").key]
    end

    perform_enqueued_jobs do
      row = copies.first.live_rows.ordered.first
      row.trash(by: members(:owner))
      row.reload.destroy_for_good(by: members(:owner))
      copies.second.destroy_for_good(by: members(:owner))
    end
    assert ActiveStorage::Blob.exists?(blob.id)
    assert blob.service.exist?(blob.key)
    assert_equal [ blob.id ], @jobs.roof.reload.files.map(&:blob_id)
  end
end

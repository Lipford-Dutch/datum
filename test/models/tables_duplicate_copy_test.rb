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

  # The source is asked about again before every chunk, as it is then.
  {
    "the member's share on it is removed" => [ true, ->(source, starter) { Sharing.new(Member.find_by!(role: "owner"), source).remove(starter) } ],
    "it is restricted away from the member" => [ false, ->(source, _) { Sharing.new(Member.find_by!(role: "owner"), source).restrict } ],
    "it goes to the trash" => [ false, ->(source, _) { source.trash(by: Member.find_by!(role: "owner")) } ],
    "it is deleted for good" => [ false, ->(source, _) { source.destroy_for_good(by: Member.find_by!(role: "owner")) } ]
  }.each do |what, (restricted, close)|
    test "a copy stops at its next chunk once its source is closed: #{what}" do
      if restricted
        Sharing.new(members(:owner), @jobs.table).restrict
        Sharing.new(members(:owner), @jobs.table).add(members(:editor), "edit")
      end
      Rows::Write.new(members(:owner)).create_rows(@jobs.table, Array.new(BulkTask::CHUNK) { { @jobs.name.key => "Job #{it}" } })
      result = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Cut short", include_rows: true)
      after_first_chunk(-> { close.call(Page.find(@jobs.table.id), members(:editor)) }) { perform_enqueued_jobs(only: BulkTaskJob) }

      task = result.task.reload
      assert_equal [ "stopped", BulkTask::CHUNK ], [ task.state, task.done ]
      assert_equal "The copy stopped after 200 of 202 rows.", task.message
      assert_equal BulkTask::CHUNK, result.table.live_rows.count, "the rows already copied stay, and no more come"
      assert_no_enqueued_jobs(only: BulkTaskJob)
    end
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

  test "after a copy, both rows keep their shared file when their file field is saved again, and no row may name another row's file" do
    photos, blob, copy = shared_file
    copy_row = copy.live_rows.ordered.first
    copy_photos = copy.fields.find_by!(name: "Photos")
    write = Rows::Write.new(members(:owner))

    added = write.update(@jobs.roof.reload, { photos.key => [ blob.signed_id, upload("second.txt") ] })
    assert added.ok?, added.problems.to_sentence
    assert_equal 2, @jobs.roof.reload.files.count

    added = write.update(copy_row.reload, { copy_photos.key => [ upload("third.txt"), blob.signed_id ] })
    assert added.ok?, added.problems.to_sentence
    assert_equal 2, copy_row.reload.files.count

    perform_enqueued_jobs do
      removed = write.update(copy_row.reload, { copy_photos.key => [] })
      assert removed.ok?, removed.problems.to_sentence
    end
    assert_includes @jobs.roof.reload.files.map(&:blob_id), blob.id
    assert blob.service.exist?(blob.key)
    kept = write.update(@jobs.roof.reload, { photos.key => [ blob.signed_id ] })
    assert kept.ok?, kept.problems.to_sentence
    assert_equal [ blob.id ], @jobs.roof.reload.files.map(&:blob_id)

    # Still refused: a file only on another row, of this table or of another.
    other = create_jobs_table(title: "Other")
    other_photos = add_field(other.table, "Photos", "attachment")
    write.update(other.roof, { other_photos.key => [ upload("theirs.txt") ] })
    theirs = other.roof.reload.files.sole.blob
    [ [ @jobs.fence, photos ], [ copy_row.reload, copy_photos ] ].each do |row, field|
      [ theirs, blob ].each do |file|
        next if file == blob && row == copy_row # the copy's own row no longer holds it, so it is another row's file now

        refused = write.update(row.reload, { field.key => [ file.signed_id ] })
        assert_equal [ "Photos has a file that could not be found." ], refused.problems, "#{row.title} named #{file.filename}"
      end
    end
    refused = write.update(copy_row.reload, { copy_photos.key => [ blob.signed_id ] })
    assert_not refused.ok?, "the copy's row let the file go; it is the source row's now"
  end

  test "a shared file is never purged as an orphan, even once the copy is deleted for good" do
    _, blob, copy = shared_file
    blob.update_columns(created_at: 3.days.ago)
    perform_enqueued_jobs { copy.destroy_for_good(by: members(:owner)) }
    PurgeOrphanedUploadsJob.perform_now
    assert blob.service.exist?(blob.key)
    assert_equal [ blob.id ], @jobs.roof.reload.files.map(&:blob_id)
  end

  test "a copied view filtering a link to the table itself by rows names the copied rows once they are in" do
    depends = add_field(@jobs.table, "Depends on", "link", { "table" => @jobs.table.id })
    Rows::Write.new(members(:owner)).update(@jobs.fence, { depends.key => [ @jobs.roof.id ] })
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view,
      "filters" => [ { "field" => depends.key, "op" => "has_any_of", "value" => [ @jobs.roof.id ] },
                     { "field" => @jobs.status.key, "op" => "is_not_empty" } ])
    Views::Edit.new(members(:owner), @jobs.table).create("name" => "Acme's", "layout" => "grid",
      "filters" => [ { "any" => [ { "field" => client.key, "op" => "has_any_of", "value" => [ clients.roof.id ] },
                                  { "field" => depends.key, "op" => "has_none_of", "value" => [ @jobs.fence.id ] } ] } ])

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Filtered", include_rows: true)
    copy = result.table
    view = copy.default_view
    assert_equal [ copy.fields.find_by!(name: "Status").key ], view.reload.filters.map { it["field"] }, "no rows of another table while the rows go in"
    perform_enqueued_jobs(only: BulkTaskJob)
    copy_depends = copy.fields.find_by!(name: "Depends on")
    copy_roof = copy.live_rows.ordered.first
    assert_includes view.reload.filters, { "field" => copy_depends.key, "op" => "has_any_of", "value" => [ copy_roof.id ] }
    assert_equal %w[Fence], Rows::Query.new(copy, member: members(:owner), filters: view.filters).result.rows.map(&:title)
    acme = copy.views.find_by!(name: "Acme's")
    copy_fence = copy.live_rows.ordered.second
    assert_equal [ { "any" => [ { "field" => copy.fields.find_by!(name: "Client").key, "op" => "has_any_of", "value" => [ clients.roof.id ] },
                                { "field" => copy_depends.key, "op" => "has_none_of", "value" => [ copy_fence.id ] } ] } ], acme.filters,
      "a link to another table keeps its rows; one to itself names the copied rows, inside an any group too"

    bare = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Bare")
    assert_equal [ bare.table.fields.find_by!(name: "Status").key ], bare.table.default_view.filters.map { it["field"] }
    assert_equal [ "the filter on Depends on in All rows", "the filter on Depends on in Acme's" ], bare.left_out
    assert_equal [ [ bare.table.fields.find_by!(name: "Client").key ] ], bare.table.views.find_by!(name: "Acme's").filters.map { |group| group["any"].map { it["field"] } }
  end

  test "a link keeps its live rows, a row in the trash is left out and counted, and the message says so" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Bolt])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    Rows::Write.new(members(:owner)).update(@jobs.roof, { client.key => [ clients.roof.id, clients.fence.id ] })
    clients.fence.trash(by: members(:owner))
    assert_equal [ clients.roof.id, clients.fence.id ], @jobs.roof.reload.values[client.key], "the source still holds both"

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Linked", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    copy_roof = result.table.live_rows.ordered.first
    assert_equal [ clients.roof.id ], copy_roof.values[result.table.fields.find_by!(name: "Client").key]
    assert_equal "Copied 2 rows into Linked. 1 value could not be copied: 1 in Client.", result.task.reload.message
  end

  test "a person field keeps a member who has been deactivated since" do
    lead = add_field(@jobs.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { lead.key => members(:editor).id })
    members(:editor).update_columns(deactivated_at: 1.day.ago)

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "People", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal members(:editor).id, result.table.live_rows.ordered.first.values[result.table.fields.find_by!(name: "Lead").key]
    assert_equal "Copied 2 rows into People.", result.task.reload.message
    refused = Rows::Write.new(members(:owner)).create(result.table, { result.table.fields.find_by!(name: "Lead").key => members(:editor).id })
    assert_not refused.ok?, "a new row still may not name a deactivated member"
  end

  test "a value a field refuses is left out of the copied row, counted, and named in the message" do
    vals = @jobs.fence.values.merge(@jobs.price.key => "not a number")
    @jobs.fence.update_columns(vals: JSON.generate(vals))

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Lossy", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    fence = result.table.live_rows.ordered.second
    assert_equal "Fence", fence.title
    assert_nil fence.values[result.table.fields.find_by!(name: "Price").key]
    assert_equal "Copied 2 rows into Lossy. 1 value could not be copied: 1 in Price.", result.task.reload.message
  end

  test "a copied view that loses a filter, sort or grouping on a field left out is named" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    add_field(@jobs.table, "Client price", "lookup", { "link" => client.key, "field" => clients.price.key })
    total = add_field(@jobs.table, "Client total", "formula", { "formula" => "SUM({Client price})" })
    made = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Open jobs", "layout" => "grid",
      "filters" => [ { "field" => client.key, "op" => "is_not_empty" }, { "field" => @jobs.status.key, "op" => "is_not_empty" } ],
      "sorts" => [ { "field" => total.key, "direction" => "desc" } ])
    assert made.ok?, made.problems.to_sentence

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Unlinked", copy_links: false)
    assert_equal [ "Client", "Client price", "Client total", "the filter on Client in Open jobs", "the sort on Client total in Open jobs" ], result.left_out
    assert_equal [ result.table.fields.find_by!(name: "Status").key ], result.table.views.find_by!(name: "Open jobs").filters.map { it["field"] }
  end

  test "a copy of 300 rows reports them as added, one event and delivery each, and nothing per linked row" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    depends = add_field(@jobs.table, "Depends on", "link", { "table" => @jobs.table.id })
    name = @jobs.name.key
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 298.times.map { |i| { name => "Job #{i}", client.key => [ [ clients.roof.id, clients.fence.id ][i % 2] ] } })
    Rows::Write.new(members(:owner)).update(@jobs.fence, { depends.key => [ @jobs.roof.id ] })
    everything = Webhook.create!(created_by: members(:owner), url: "https://example.com/all", events: Webhook::EVENTS)
    on_clients = Webhook.create!(created_by: members(:owner), url: "https://example.com/clients", events: Webhook::EVENTS, table_ids: [ clients.table.id ])
    events = Event.maximum(:id).to_i

    result = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Many", include_rows: true)
    perform_enqueued_jobs(only: BulkTaskJob)
    copy = result.table
    assert_equal 300, copy.live_rows.count
    assert_equal 298, Link.where(field_id: copy.fields.find_by!(name: "Client").options["partner"]).count, "the clients link to the copied rows"
    added = Event.where(id: (events + 1)..)
    assert_equal({ "row.created" => 300 }, added.where.not(kind: %w[field.created field.updated]).group(:kind).count)
    assert_equal [ copy.id ], added.where(kind: "row.created").distinct.pluck(:table_id)
    assert_equal({ "row.created" => 300 }, Delivery.where(webhook_id: everything.id).group(:event).count)
    assert_equal 0, Delivery.where(webhook_id: on_clients.id).count
  end

  private
    def upload(name)
      Rack::Test::UploadedFile.new(StringIO.new("contents of #{name}"), "text/plain", original_filename: name)
    end

    # Photos on Roof, and a copy with rows sharing its file: [field, blob, copy].
    def shared_file
      photos = add_field(@jobs.table, "Photos", "attachment")
      Rows::Write.new(members(:owner)).update(@jobs.roof, { photos.key => [ upload("plan.txt") ] })
      copy = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Shared", include_rows: true).table
      perform_enqueued_jobs(only: BulkTaskJob)
      [ photos, @jobs.roof.reload.files.sole.blob, copy ]
    end

    # Runs the block; close is called once the copy's first chunk is in.
    def after_first_chunk(close)
      call = Tables::Duplicate::Rows.instance_method(:call)
      chunks = 0
      Tables::Duplicate::Rows.define_method(:call) { |items| call.bind_call(self, items).tap { close.call if (chunks += 1) == 1 } }
      yield
    ensure
      Tables::Duplicate::Rows.define_method(:call, call)
    end
end

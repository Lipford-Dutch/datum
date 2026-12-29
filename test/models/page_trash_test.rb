require "test_helper"

class PageTrashTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "trashing a parent hides its descendants; restoring brings them back" do
    pages(:projects).trash
    visible = Access.new(members(:owner)).visible

    assert_not_includes visible, pages(:plans)
    assert_not_includes visible, pages(:drawings)
    assert_nil pages(:drawings).reload.trashed_at, "descendants are trashed by being under it"

    pages(:projects).restore
    assert_includes visible.reload, pages(:drawings)
    assert_equal pages(:plans), pages(:drawings).reload.parent
  end

  test "a restore goes back where it was" do
    pages(:plans).trash
    pages(:plans).restore

    assert_equal [ pages(:plans) ], pages(:projects).children.to_a
  end

  test "a restore whose parent is in the trash lands at the top level" do
    pages(:plans).trash
    pages(:projects).trash
    pages(:plans).restore

    assert_nil pages(:plans).reload.parent_id
    assert_equal pages(:plans), Page.where(parent_id: nil).untrashed.ordered.last
    assert_includes Access.new(members(:owner)).visible, pages(:drawings)
  end

  # The restoring request read the page before another request moved and
  # trashed it, so its copy holds a place that is no longer the page's.
  test "a restore by a page read before it moved lands last at the top level, out of the trash" do
    later = 3.times.map { Page.add(parent: pages(:projects), created_by: members(:owner), title: "Later #{it}") }.last
    stale = Page.find(later.id) # read at position 3, the next free place at the top level
    later.move_to(parent: pages(:projects), before: pages(:plans))
    later.trash
    pages(:projects).trash

    stale.restore

    assert_nil later.reload.trashed_at
    assert_equal later, Page.where(parent_id: nil).untrashed.ordered.last
    assert_equal [ 0, 1, 2, 3 ], Page.where(parent_id: nil).order(:position).pluck(:position), "no two top-level pages share a position"
  end

  test "a restore whose parent was deleted for good lands at the top level" do
    pages(:plans).trash
    pages(:projects).trash
    pages(:projects).destroy_for_good

    assert_nil pages(:plans).reload.parent_id, "kept in the trash on its own"
    pages(:plans).restore
    assert_includes Access.new(members(:owner)).visible, pages(:plans)
  end

  test "deleting for good removes the page and everything under it" do
    pages(:projects).trash
    assert_difference -> { Page.count }, -3 do
      pages(:projects).destroy_for_good
    end
  end

  test "the purge removes only pages trashed more than 30 days ago, and their files" do
    old = Page.add(created_by: members(:editor), title: "Old")
    child = Page.add(created_by: members(:editor), parent: old, title: "Child")
    child.update!(body: ActionText::Content.new("").append_attachables(upload("old.txt")))
    recent = Page.add(created_by: members(:editor), title: "Recent")
    recent.update!(body: ActionText::Content.new("").append_attachables(upload("recent.txt")))
    old.update!(trashed_at: 31.days.ago)
    recent.update!(trashed_at: 29.days.ago)
    old_file = child.body.embeds.blobs.sole
    old_path = ActiveStorage::Blob.service.path_for(old_file.key)
    assert File.exist?(old_path)

    perform_enqueued_jobs { PurgeTrashJob.perform_now }

    assert_not Page.exists?(old.id)
    assert_not Page.exists?(child.id)
    assert_not ActiveStorage::Blob.exists?(old_file.id)
    assert_not File.exist?(old_path), "the file is deleted from disk"
    assert Page.exists?(recent.id)
    assert recent.body.embeds.blobs.sole.service.exist?(recent.body.embeds.blobs.sole.key)
    assert Page.exists?(pages(:old_notes).id), "trashed 2 days ago"
    assert Page.exists?(pages(:handbook).id)
  end

  test "one page that cannot be deleted does not stop the purge for the others" do
    # Deeper than the walk guard, built straight in the table: deleting it fails.
    stuck = Page.create!(created_by: members(:owner), title: "Stuck", trashed_at: 40.days.ago)
    (Page::Tree::WALK_LIMIT + 5).times.reduce(stuck) { |parent, i| Page.create!(parent: parent, created_by: members(:owner), title: "Under #{i}") }
    old = Page.add(created_by: members(:editor), title: "Old")
    old.update!(trashed_at: 31.days.ago)

    assert_equal 1, Page.purge_expired
    assert Page.exists?(stuck.id), "left whole in the trash"
    assert_not Page.exists?(old.id)
  end

  test "deleting for good that is rolled back leaves the files" do
    jobs = create_jobs_table
    photos = add_field(jobs.table, "Photos", "attachment")
    file = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")
    Rows::Write.new(members(:owner)).update(jobs.roof, { photos.key => [ file ] })
    jobs.table.update!(body: ActionText::Content.new("").append_attachables(upload("notes.txt")))
    blobs = [ jobs.roof.reload.files.sole.blob, jobs.table.body.embeds.blobs.sole ]

    perform_enqueued_jobs do
      Page.transaction do
        jobs.table.destroy_for_good
        raise ActiveRecord::Rollback
      end
    end
    assert Page.exists?(jobs.table.id)
    blobs.each { assert ActiveStorage::Blob.find(it.id).service.exist?(it.key), it.filename.to_s }

    perform_enqueued_jobs { Page.find(jobs.table.id).destroy_for_good }
    blobs.each { assert_not it.service.exist?(it.key), it.filename.to_s }
  end

  private
    def upload(name)
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new("contents of #{name}"), filename: name, content_type: "text/plain")
    end
end

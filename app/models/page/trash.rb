# Deleting a page moves it to the trash: trashed_at is set on the page deleted
# and everything under it is in the trash by being under it. A restore puts
# it back where it was, or at the top level when its parent is gone or in the
# trash. Deleting for good removes the page, everything under it, and their
# files; a descendant that was trashed on its own stays in the trash, at the
# top level, until its own time is up.
module Page::Trash
  extend ActiveSupport::Concern

  KEEP_FOR = 30.days

  # Raised when a member would move to the trash, or delete for good, a page
  # holding pages they may not edit (restricted away from them). The sentence
  # admits that such a page exists under one they edit, and nothing more.
  class Locked < StandardError
    def initialize(message = "This page holds pages you cannot change. Ask an owner to delete it.") = super
  end

  # Pages under :id that go with it: those not trashed on their own, and every
  # row of a table that goes (a row cannot outlive its table).
  SUBTREE_IDS = <<~SQL.squish
    WITH RECURSIVE down(id, depth, kind) AS (
      SELECT id, 0, kind FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, down.depth + 1, pages.kind FROM pages JOIN down ON pages.parent_id = down.id
      WHERE (pages.trashed_at IS NULL OR pages.kind = 'row') AND down.depth < #{Page::Tree::WALK_LIMIT}
    )
    SELECT id, depth, kind FROM down
  SQL

  included do
    scope :trashed, -> { where.not(trashed_at: nil) }
    scope :untrashed, -> { where(trashed_at: nil) }
    scope :expired, -> { trashed.where(trashed_at: ...KEEP_FOR.ago) }
  end

  # What emptying the trash did: pages deleted, pages kept because they hold
  # pages the member may not change, and pages that failed.
  Emptied = Data.define(:deleted, :kept, :failed)

  class_methods do
    # #54: empties the trash as access's member may: an owner everything in
    # it, an editor each page in it they may edit (Access#trashed), with
    # everything under it. A page holding pages they may not change stays in
    # the trash (kept), as it would if they deleted it on its own.
    def empty_trash(access)
      deleted = kept = failed = 0
      access.trashed.to_a.each do |page|
        page.destroy_for_good(by: access.member)
        deleted += 1
      rescue Page::Trash::Locked
        kept += 1
      rescue StandardError => error
        Rails.logger.error("Could not delete page #{page.id} for good: #{error.class}: #{error.message}")
        failed += 1
      end
      Emptied.new(deleted:, kept:, failed:)
    end

    # The recurring purge: every page trashed more than KEEP_FOR ago, for good.
    # Returns how many could not be deleted.
    def purge_expired
      destroy_each_for_good(expired.find_each)
    end

    # Deletes each page for good on its own, so one that fails does not stop
    # the others; a failure is logged and the page stays in the trash.
    # Returns how many failed.
    def destroy_each_for_good(pages)
      pages.count do |page|
        page.destroy_for_good
        false
      rescue StandardError => error
        Rails.logger.error("Could not delete page #{page.id} for good: #{error.class}: #{error.message}")
        true
      end
    end
  end

  def trashed? = trashed_at.present?

  # True when this page or one of its ancestors is trashed.
  def in_trash? = path.any?(&:trashed?)

  # by: the member doing it (nil: datum itself); see check_removable!.
  def trash(by: Current.member)
    transaction do
      self.class.uncached { check_removable!(by) }
      update!(trashed_at: Time.current) unless trashed?
    end
  end

  def restore
    transaction do
      self.class.uncached do
        reload # as it is now: another request may have moved or trashed it since this copy was read
        if row? && parent_gone?
          raise Page::Tree::InvalidMove, "Restore the table #{parent&.name} first: this row belongs to it"
        elsif parent_id && parent_gone?
          Sharing.keep_restriction(self)
          self.parent = nil
          self.position = self.class.next_position(nil)
        end
        update!(trashed_at: nil)
      end
    end
  end

  # In a savepoint of its own, so a failure leaves nothing half deleted even
  # when called inside a larger transaction. by: as for trash.
  def destroy_for_good(by: Current.member)
    transaction(requires_new: true) do
      self.class.uncached do
        check_removable!(by)
        found = self.class.connection.select_rows(self.class.sanitize_sql([ SUBTREE_IDS, { id: id } ]))
        rows, pages = found.partition { it.last == "row" }
        ids = pages.sort_by { -it.second }.map(&:first)
        orphans = self.class.trashed.not_rows.where(parent_id: ids).where.not(id: ids)
        orphans.each { Sharing.keep_restriction(it) }
        orphans.update_all(parent_id: nil)
        destroy_rows_for_good(rows.map(&:first), by: by)
        self.class.where(id: ids).in_order_of(:id, ids).each do |page|
          Fields::Unlink.new(page, by: by).call if page.table? # M6: links to it from other tables go too
          Search::Index.remove(page.id) # M13
          Webhook.table_deleted(page) if page.table?
          page.destroy! # its files are purged once this commits (Active Storage)
        end
      end
    end
  end

  private
    # A member may remove a page only if they may edit every page under it,
    # read inside the transaction that removes it. Owners always may, and so
    # does datum itself (the 30-day purge). A row holds no pages.
    def check_removable!(by)
      return if by.nil? || row?

      raise Locked unless Access.new(by).allow_below?(self)
    end

    # A table's rows go in a few statements, not one destroy each, so a table
    # of 10,000 rows is deleted for good in one request. Their files (field
    # attachments and body embeds) are purged with them, and their links.
    def destroy_rows_for_good(ids, by: nil)
      return if ids.empty?

      ids.each_slice(500) do |slice|
        texts = ActionText::RichText.where(record_type: "Page", record_id: slice)
        attachments = ActiveStorage::Attachment.where(record_type: "Page", record_id: slice)
          .or(ActiveStorage::Attachment.where(record_type: "ActionText::RichText", record_id: texts.select(:id)))
        blob_ids = attachments.pluck(:blob_id)
        # Their links go with them (M6); the rows linked to them follow.
        Rows::Write.new(by).deleting_rows(slice) do
          attachments.delete_all
          texts.delete_all
          Notification.where(page_id: slice).delete_all
          Comment.delete_for_pages(slice)
          Change.where(page_id: slice).delete_all
          Search::Index.remove(slice) # M13
          self.class.where(id: slice).delete_all
        end
        blobs = ActiveStorage::Blob.where(id: blob_ids).to_a
        # Never before: a rollback brings the rows back, and their files must still be there.
        ActiveRecord.after_all_transactions_commit { blobs.each(&:purge_later) }
      end
    end

    def parent_gone?
      found = self.class.find_by(id: parent_id)
      found.nil? || found.self_and_ancestors.any?(&:trashed?)
    end
end

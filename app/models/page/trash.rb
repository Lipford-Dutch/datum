# Deleting a page moves it to the trash: trashed_at is set on the page deleted
# and everything under it is in the trash by being under it. A restore puts
# it back where it was, or at the top level when its parent is gone or in the
# trash. Deleting for good removes the page, everything under it, and their
# files; a descendant that was trashed on its own stays in the trash, at the
# top level, until its own time is up.
module Page::Trash
  extend ActiveSupport::Concern

  KEEP_FOR = 30.days

  # Pages under :id that go with it: those not trashed on their own.
  SUBTREE_IDS = <<~SQL.squish
    WITH RECURSIVE down(id, depth) AS (
      SELECT :id, 0
      UNION ALL
      SELECT pages.id, down.depth + 1 FROM pages JOIN down ON pages.parent_id = down.id
      WHERE pages.trashed_at IS NULL AND down.depth < #{Page::Tree::DEPTH_LIMIT}
    )
    SELECT id, depth FROM down
  SQL

  included do
    scope :trashed, -> { where.not(trashed_at: nil) }
    scope :untrashed, -> { where(trashed_at: nil) }
    scope :expired, -> { trashed.where(trashed_at: ...KEEP_FOR.ago) }
  end

  class_methods do
    # The recurring purge: every page trashed more than KEEP_FOR ago, for good.
    def purge_expired
      expired.find_each(&:destroy_for_good)
    end
  end

  def trashed? = trashed_at.present?

  # True when this page or one of its ancestors is trashed.
  def in_trash? = path.any?(&:trashed?)

  def trash
    update!(trashed_at: Time.current) unless trashed?
  end

  def restore
    transaction do
      self.class.uncached do
        if parent_id && parent_gone?
          self.parent = nil
          self.position = self.class.next_position(nil)
        end
        update!(trashed_at: nil)
      end
    end
  end

  def destroy_for_good
    transaction do
      self.class.uncached do
        rows = self.class.connection.select_rows(self.class.sanitize_sql([ SUBTREE_IDS, { id: id } ]))
        ids = rows.sort_by { -it.last }.map(&:first)
        self.class.trashed.where(parent_id: ids).where.not(id: ids).update_all(parent_id: nil)
        self.class.where(id: ids).in_order_of(:id, ids).each do |page|
          page.rich_text_body&.embeds&.each(&:purge)
          page.destroy!
        end
      end
    end
  end

  private
    def parent_gone?
      found = self.class.find_by(id: parent_id)
      found.nil? || found.self_and_ancestors.any?(&:trashed?)
    end
end

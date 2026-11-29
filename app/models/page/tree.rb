# Where a page sits in the tree: its ancestors, its descendants, and moving
# it. Siblings are ordered by position, then id, so equal positions (two pages
# added at once) still give one stable order; a move renumbers the siblings
# it lands among. Every check that guards a write reads uncached inside the
# write's transaction, which SQLite begins IMMEDIATE, so two moves at once are
# checked one after the other.
module Page::Tree
  extend ActiveSupport::Concern

  # Raised for a move under the page itself, one of its descendants, or into the trash.
  class InvalidMove < StandardError; end

  # Guards the walks below against a loop in the data; the tree never has one.
  DEPTH_LIMIT = 1_000

  SELF_AND_ANCESTORS = <<~SQL.squish
    WITH RECURSIVE up(id, parent_id, depth) AS (
      SELECT id, parent_id, 0 FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, pages.parent_id, up.depth + 1 FROM pages JOIN up ON pages.id = up.parent_id
      WHERE up.depth < #{DEPTH_LIMIT}
    )
    SELECT pages.* FROM pages JOIN up ON pages.id = up.id ORDER BY up.depth
  SQL

  # Pages outside the trash: reached from the top level without passing a trashed page.
  LIVE_IDS = <<~SQL.squish
    WITH RECURSIVE live(id, depth) AS (
      SELECT id, 0 FROM pages WHERE parent_id IS NULL AND trashed_at IS NULL
      UNION ALL
      SELECT pages.id, live.depth + 1 FROM pages JOIN live ON pages.parent_id = live.id
      WHERE pages.trashed_at IS NULL AND live.depth < #{DEPTH_LIMIT}
    )
    SELECT id FROM live
  SQL

  included do
    after_save { @path = nil }
    scope :live, -> { where("pages.id IN (#{LIVE_IDS})") }
  end

  class_methods do
    # Adds a page at the end of its siblings (parent nil: the top level).
    # The caller has already asked Access whether the member may.
    def add(created_by:, parent: nil, title: "", kind: "page")
      transaction do
        raise InvalidMove, "Pages cannot be added inside a page in the trash" if parent && uncached { parent.reload.in_trash? }

        create!(parent:, created_by:, title:, kind:, position: next_position(parent&.id))
      end
    end

    def next_position(parent_id)
      uncached { where(parent_id: parent_id).maximum(:position) || -1 } + 1
    end
  end

  # [self, parent, grandparent, ...], fresh from the database.
  def self_and_ancestors
    self.class.find_by_sql([ SELF_AND_ANCESTORS, { id: id } ])
  end

  # The same, read once per instance: what Access and the breadcrumb use.
  def path
    @path ||= self_and_ancestors
  end

  # Ancestors from the top level down, for a breadcrumb.
  def ancestors = path.drop(1).reverse

  def reload(*)
    @path = nil
    super
  end

  # Moves the page to parent (nil: the top level), just before the sibling
  # before, or last when before is nil or no longer a child of parent.
  # Raises InvalidMove for a parent that is the page itself, one of its
  # descendants, or in the trash.
  def move_to(parent:, before: nil)
    transaction do
      self.class.uncached do
        check_move_into(parent)
        siblings = self.class.where(parent_id: parent&.id).where.not(id: id).ordered.to_a
        index = siblings.index { it.id == before&.id } || siblings.size
        siblings.insert(index, self)

        siblings.each_with_index do |sibling, position|
          sibling.update_column(:position, position) if sibling != self && sibling.position != position
        end
        self.parent = parent
        self.position = index
        self.tree_moved = true
        self.updated_at = Time.current # a move is an edit, even one that changes no column
        save!
      end
    end
  end

  private
    attr_accessor :tree_moved

    def check_move_into(parent)
      return if parent.nil?

      path = parent.self_and_ancestors
      raise InvalidMove, "A page cannot move inside itself" if path.any? { it.id == id }
      raise InvalidMove, "A page cannot move into the trash" if path.any?(&:trashed?)
    end
end

# Where a page sits in the tree: its ancestors, its descendants, and moving
# it. Siblings are ordered by position, then id, so equal positions (two pages
# added at once) still give one stable order; a move renumbers the siblings
# it lands among. Every check that guards a write reads uncached inside the
# write's transaction, which SQLite begins IMMEDIATE, so two moves at once are
# checked one after the other; the page itself is read again there too, since
# a position its copy already holds is not written (dirty tracking).
module Page::Tree
  extend ActiveSupport::Concern

  # Raised for a move under the page itself, one of its descendants, into the
  # trash, or deeper than MAX_DEPTH. The message is a sentence for the member.
  class InvalidMove < StandardError; end

  # How deep pages may nest: a top-level page is at depth 1.
  MAX_DEPTH = 30

  # Guards the walks below against a loop in the data; well above MAX_DEPTH,
  # so a walk never stops short on a tree that was built through this module.
  WALK_LIMIT = 100

  SELF_AND_ANCESTORS = <<~SQL.squish
    WITH RECURSIVE up(id, parent_id, depth) AS (
      SELECT id, parent_id, 0 FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, pages.parent_id, up.depth + 1 FROM pages JOIN up ON pages.id = up.parent_id
      WHERE up.depth < #{WALK_LIMIT}
    )
    SELECT pages.* FROM pages JOIN up ON pages.id = up.id ORDER BY up.depth
  SQL

  # The same for many pages at once: each row says whose path it is on.
  PATHS_OF = <<~SQL.squish
    WITH RECURSIVE up(start_id, id, parent_id, depth) AS (
      SELECT id, id, parent_id, 0 FROM pages WHERE id IN (%s)
      UNION ALL
      SELECT up.start_id, pages.id, pages.parent_id, up.depth + 1 FROM up CROSS JOIN pages ON pages.id = up.parent_id
      WHERE up.depth < #{WALK_LIMIT}
    )
    SELECT pages.*, up.start_id FROM up CROSS JOIN pages ON pages.id = up.id ORDER BY up.start_id, up.depth
  SQL

  # Pages in the trash, rows aside: each trashed page and everything under it.
  # Walked down from the trashed pages along (parent_id, position), so it costs
  # what is in the trash, not what is in the workspace; it never steps into a
  # table's rows (rows are leaves, and never in the list it serves).
  # UNION stops at a page seen before.
  IN_TRASH_IDS = <<~SQL.squish
    WITH RECURSIVE gone(id) AS (
      SELECT id FROM pages WHERE trashed_at IS NOT NULL AND kind != 'row'
      UNION
      SELECT pages.id FROM pages JOIN gone ON pages.parent_id = gone.id WHERE pages.kind != 'row'
    )
    SELECT id FROM gone
  SQL

  # How many levels a page and its descendants span (1 for a page with none),
  # trashed descendants included, since a restore brings them back.
  SUBTREE_HEIGHT = <<~SQL.squish
    WITH RECURSIVE down(id, depth) AS (
      SELECT :id, 1
      UNION ALL
      SELECT pages.id, down.depth + 1 FROM pages JOIN down ON pages.parent_id = down.id
      WHERE down.depth < #{WALK_LIMIT}
    )
    SELECT MAX(depth) FROM down
  SQL

  included do
    after_save { @path = nil }
    # Pages and tables outside the trash; never rows, which are read through
    # their table (Access#rows_of).
    scope :live, -> { not_rows.where("pages.id NOT IN (#{IN_TRASH_IDS})") }
  end

  class_methods do
    # Adds a page at the end of its siblings (parent nil: the top level).
    # The caller has already asked Access whether the member may. Only plain
    # pages: a table comes from Page.add_table (with its primary field and
    # first view) and a row from Rows::Write, and no other way.
    def add(created_by:, parent: nil, title: "")
      place("page", created_by:, parent:, title:)
    end

    # The path of each page whose id this SQL finds, itself first, in one query.
    def paths_of(ids)
      find_by_sql(format(PATHS_OF, ids)).chunk_while { |a, b| a[:start_id] == b[:start_id] }.to_a
    end

    def too_deep_message = "Pages can be nested at most #{MAX_DEPTH} levels deep"

    # A row goes in a table, and nothing else does; nothing goes in a row.
    def check_kind_fits(kind, parent)
      if kind == "row"
        raise InvalidMove, "A row belongs to a table" unless parent&.table?
      elsif parent&.table?
        raise InvalidMove, "Pages cannot be added inside a table: add a row instead"
      elsif parent&.row?
        raise InvalidMove, "Pages cannot be added inside a row"
      end
    end

    # The levels a new page takes: a table keeps one free for its rows.
    def levels_for(kind) = kind == "table" ? 2 : 1

    def next_position(parent_id)
      uncached { where(parent_id: parent_id).maximum(:position) || -1 } + 1
    end

    private
      # A page of kind at the end of parent's children, once the tree's
      # rules allow it; the block sees the page before it is saved.
      def place(kind, created_by:, parent:, title:, &)
        transaction do
          check_kind_fits(kind, parent)
          if parent
            path = uncached { parent.self_and_ancestors }
            raise InvalidMove, "Pages cannot be added inside a page in the trash" if path.any?(&:trashed?)
            raise InvalidMove, too_deep_message if path.size + levels_for(kind) > MAX_DEPTH
          end

          create!(parent:, created_by:, title:, kind:, position: next_position(parent&.id), &)
        end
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
  # descendants, or in the trash, or one that would put the page or anything
  # under it deeper than MAX_DEPTH. A move that changes who can see the page
  # (Sharing.move_notice) needs sharing_confirmed: the mover was told first.
  # switch_off_links: the public links at or under the page that the mover
  # (by) may edit are switched off in the same step.
  def move_to(parent:, before: nil, sharing_confirmed: false, switch_off_links: false, by: Current.member)
    transaction do
      self.class.uncached do
        reload # the caller's copy may predate another move; a stale position would not be written
        check_move_into(parent)
        check_sharing_confirmed(parent, by) unless sharing_confirmed
        Sharing.switch_off_links(by, Sharing.links_below(self)) if switch_off_links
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
      raise InvalidMove, "A row moves only within its table" if row?
      return if parent.nil?

      self.class.check_kind_fits(kind, parent)
      path = parent.self_and_ancestors
      raise InvalidMove, "A page cannot move inside itself" if path.any? { it.id == id }
      raise InvalidMove, "A page cannot move into the trash" if path.any?(&:trashed?)
      raise InvalidMove, self.class.too_deep_message if path.size + subtree_height > MAX_DEPTH
    end

    def check_sharing_confirmed(parent, by)
      notice = Sharing.move_notice(self, parent, member: by)
      return if notice.empty?

      raise InvalidMove, "Moving #{name} there changes who can see it. #{notice.join(" ")} Use Move to… to see this and confirm"
    end

    # A table counts its rows' level even while it has none.
    def subtree_height
      height = self.class.connection.select_value(self.class.sanitize_sql([ SUBTREE_HEIGHT, { id: id } ])).to_i
      table? ? [ height, 2 ].max : height
    end
end

# The one access check for pages: may this member view, or edit, this page?
# Every controller action for pages, and later the API, MCP, forms and public
# links, asks here and nowhere else. It walks up the tree from the page, so a
# share on an ancestor or a public link (M9) can decide the answer without
# any caller changing.
#
# In M2 the answer comes from the role (a viewer may view; an editor or owner
# may view and edit) and from the trash: a page in the trash, or under a page
# in the trash, is visible only in the trash.
class Access
  LEVELS = %i[view edit].freeze

  attr_reader :member

  def initialize(member)
    @member = member
    @checked = false
  end

  # level: :view or :edit. page: a Page, or nil for the top level of the
  # tree (editing it means adding a page there). trashed: true asks about a
  # page in the trash itself (restore, delete for good): only a page that was
  # deleted, and only for a member who could edit it.
  def allow?(level, page, trashed: false)
    raise ArgumentError, "unknown level #{level.inspect}" unless level.in?(LEVELS)

    checked!
    path = page ? page.path : []
    return false unless whole?(path)

    if trashed
      page&.trashed? && role_allows?(:edit, path)
    else
      path.none?(&:trashed?) && role_allows?(level, path)
    end
  end

  # The pages outside the trash this member may see.
  def visible
    checked!
    role_allows?(:view, []) ? Page.live : Page.none
  end

  # The live children of parent (nil: the top level) this member may see, in order.
  def children_of(parent)
    return Page.none unless allow?(:view, parent)

    Page.untrashed.where(parent_id: parent&.id).ordered
  end

  # The trashed pages this member could edit: what the trash screen lists.
  def trashed
    checked!
    role_allows?(:edit, []) ? Page.trashed : Page.none
  end

  # True once any question has been asked (controllers verify it).
  def checked? = @checked

  private
    # A walk that stopped before the top level (a tree deeper than the walk
    # guard, which Page::Tree::MAX_DEPTH prevents) proves nothing: refuse.
    def whole?(path)
      path.empty? || path.last.parent_id.nil?
    end

    # path is the page and its ancestors, nearest first; M9 reads shares from it.
    def role_allows?(level, _path)
      case level
      when :view then member&.viewer? || false
      when :edit then member&.editor? || false
      end
    end

    def checked!
      @checked = true
      ActiveSupport::Notifications.instrument("check.access", member_id: member&.id)
    end
end

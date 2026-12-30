# The one access check for pages: may this member, or this public link, view
# or edit this page? Every controller action for pages, the files, the live
# updates, the API, MCP and forms ask here and nowhere else.
#
# The role decides first: a viewer may view; an editor or owner may view and
# edit; a deactivated member nothing. Then the nearest restricted page on the
# way up from the page (the page itself included) decides who gets in: only
# members with a share on it, at the share's level capped by their role.
# Owners always get in. A page with no restricted page above it is open.
#
# A public link (a Share with a token) lets anyone holding it view its page
# and everything under it, except what is restricted below the linked page.
# It never edits. A view's public link (#103) views that view's table and
# the rows the view keeps now, and nothing else: no page above or beside
# it, no other table, no file outside a field the view shows
# (Access::ViewLink). What it shows from another table, its maker vouches
# for: they may view that table now (vouched?).
#
# A public form (a form view whose link is switched on) adds rows to its own
# table and does nothing else: it may edit that table only (adding a row is
# editing it), never view anything, and only while neither the table nor any
# page above it is restricted. Rows::Write lets it add rows and nothing more.
#
# A page in the trash, or under one, is visible only in the trash.
class Access
  LEVELS = %i[view edit].freeze

  # Raised by the objects that change data (Rows::Write, Fields::Shape,
  # Sharing) when the member may not; controllers have already answered 404.
  class Denied < StandardError; end

  # The pages a member cannot see at a level: each restricted page they have
  # no share on (at that level), and everything under it that is not
  # restricted itself (a restricted page below decides for its own part).
  # Walked down from the restricted pages along parent_id, so it costs what
  # those pages hold, not what the workspace holds, and never steps into a
  # table's rows: a row follows its table. Pages nest at most
  # Page::Tree::MAX_DEPTH deep, so the walk is that deep at most; WALK_LIMIT
  # only guards against bad data.
  HIDDEN_IDS = <<~SQL.squish
    WITH RECURSIVE hidden(id, depth) AS (
      SELECT pages.id, 1 FROM pages
      WHERE pages.restricted AND pages.id NOT IN (
        SELECT shares.page_id FROM shares WHERE shares.member_id = :member_id AND shares.level IN (:levels))
      UNION ALL
      SELECT pages.id, hidden.depth + 1 FROM pages JOIN hidden ON pages.parent_id = hidden.id
      WHERE pages.kind != 'row' AND NOT pages.restricted AND hidden.depth < #{Page::Tree::WALK_LIMIT}
    )
    SELECT id FROM hidden
  SQL

  # Whether any page under :id is restricted without an edit share for the
  # member, walked down through pages (a table's rows follow it, so none is
  # walked), trashed ones too.
  LOCKED_BELOW = <<~SQL.squish
    WITH RECURSIVE down(id, kind, restricted, depth) AS (
      SELECT id, kind, restricted, 0 FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, pages.kind, pages.restricted, down.depth + 1 FROM pages JOIN down ON pages.parent_id = down.id
      WHERE down.kind = 'page' AND down.depth < #{Page::Tree::WALK_LIMIT}
    )
    SELECT 1 FROM down WHERE down.depth > 0 AND down.restricted AND down.id NOT IN (
      SELECT shares.page_id FROM shares WHERE shares.member_id = :member_id AND shares.level = 'edit')
    LIMIT 1
  SQL

  # What holds a blob; a resized image is held through the original. The plus
  # signs keep SQLite to the index on blob_id: by type it would read every
  # resized image there is.
  HELD = <<~SQL.squish
    WITH held(record_type, record_id) AS (
      SELECT record_type, record_id FROM active_storage_attachments
      WHERE blob_id = :blob_id AND +record_type != 'ActiveStorage::VariantRecord'
      UNION
      SELECT original.record_type, original.record_id FROM active_storage_attachments resized
      CROSS JOIN active_storage_variant_records variant ON variant.id = resized.record_id
      CROSS JOIN active_storage_attachments original ON original.blob_id = variant.blob_id
      WHERE resized.blob_id = :blob_id AND +resized.record_type = 'ActiveStorage::VariantRecord'
    )
  SQL

  # The ids of the pages holding a blob, in their bodies or their rows'
  # attachment fields.
  HOLDING = <<~SQL.squish
    #{HELD} SELECT record_id FROM held WHERE record_type = 'Page'
    UNION
    SELECT texts.record_id FROM held CROSS JOIN action_text_rich_texts texts ON texts.id = held.record_id
    WHERE held.record_type = 'ActionText::RichText' AND texts.record_type = 'Page'
  SQL

  attr_reader :member, :link, :form

  # member: who is asking (nil: nobody signed in). link: a public link that
  # is switched on (Share.find_link), for a visitor holding its token.
  # form: a form view whose public link is on (View.find_form), for a row
  # sent through it.
  def initialize(member, link: nil, form: nil)
    @member = member
    @link = link
    @form = form
    @checked = false
  end

  # The nearest restricted page on the way up from page (itself included),
  # whose shares decide who gets in; nil when the page is open.
  def self.decider(page) = page&.path&.find(&:restricted?)

  # The active members who may view page: who a live update about it may
  # reach. A scope, so it costs one query whatever the number of members.
  def self.members_who_may_view(page)
    path = page.self_and_ancestors
    return Member.none if path.empty? || !path.last.parent_id.nil? || path.any?(&:trashed?)

    decider = path.find(&:restricted?)
    return Member.active unless decider

    Member.active.where(role: "owner").or(Member.active.where(id: Share.where(page_id: decider.id).for_members.select(:member_id)))
  end

  # Whether everyone who may view other may view page too: what lets page be
  # named there (#144). Where other is open and page is not, no, whoever is
  # on page's list today: the next member would not be. Read fresh, not from
  # page's path: a copy is restricted while its fields are made.
  def self.as_open_as?(page, other)
    decider, theirs = [ page, other ].map { |asked| asked.self_and_ancestors.find(&:restricted?) }
    return true if decider.nil? || decider == theirs
    return false if theirs.nil?

    members_who_may_view(other).where.not(id: members_who_may_view(page).select(:id)).none?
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
      page&.trashed? && grants?(:edit, path)
    else
      path.none?(&:trashed?) && grants?(level, path)
    end
  end

  # Whether this member or link would be allowed to view page if it were not
  # in the trash: used by Embeds.state so a trashed table the reader may not
  # view stays :hidden instead of revealing it was moved to the trash.
  def grants_view?(page)
    checked!
    path = page ? page.path : []
    whole?(path) && grants?(:view, path)
  end

  # May this member edit every page under page: what moving it to the trash,
  # or deleting it for good, needs besides editing the page itself. Owners
  # always may. One query, walked down from the page.
  def allow_below?(page)
    checked!
    return false unless member&.editor?
    return true if member.owner?

    Page.connection.select_value(Page.sanitize_sql([ LOCKED_BELOW, { id: page.id, member_id: member.id } ])).nil?
  end

  # The ancestors of page this member or link may view, top level first:
  # what a breadcrumb may name. Read from the page's path, asking once per
  # restricted page on it, not once per ancestor.
  def visible_ancestors(page)
    checked!
    path = page.path
    return [] unless whole?(path) && view_link.nil?

    memo = {}
    path.each_index.drop(1).select { |i| path.drop(i).none?(&:trashed?) && grants?(:view, path.drop(i), memo) }.map { path[it] }.reverse
  end

  # May see this stored file: it is held (in a body, or a row's attachment
  # field) by a page this member or link may view. A file held by nothing
  # yet (just uploaded) only by a member who may add pages.
  def allow_file?(blob)
    checked!
    return false unless blob

    holders = holders_of(blob)
    return allow?(:edit, nil) if holders.empty?
    return holders.any? { it.is_a?(Page) && it.row? && allow?(:view, it) && view_link.shows_file?(it, blob) } if view_link

    holders.any? { it.is_a?(Page) && allow?(:view, it) }
  end

  # Whether a page this member may view holds the stored file with this id:
  # what allow_file? says of a held one.
  def sees_file_held?(blob_id) = sees_any?(Page.sanitize_sql([ HOLDING, { blob_id: blob_id.to_i } ]))

  # Whether this member may view the table of the view with this id: what
  # allow? says of that table.
  def sees_view?(view_id) = sees_any?(View.where(id: view_id.to_i).select(:table_id).to_sql)

  # May this view link's maker view table now (#103): what lets the link's
  # visitor see a value worked out from another table, a linked row's name
  # among them (Computed::Sources). Only a view link vouches; anyone else
  # sees what they may view themselves.
  def vouched?(table)
    checked!
    (view_link&.drawable? && table&.table? && view_link.maker.allow?(:view, table)) || false
  end

  # The reach of a view's public link (Access::ViewLink); nil for anyone else.
  def view_link
    @view_link = (Access::ViewLink.new(link, self) if link&.view_link?) unless defined?(@view_link)
    @view_link
  end

  # The pages outside the trash this member may see.
  def visible
    checked!
    return Page.none unless member&.viewer?

    member.owner? ? Page.live : Page.live.where("pages.id NOT IN (#{HIDDEN_IDS})", hidden_binds(:view))
  end

  # The live children of parent (nil: the top level) this member or link may
  # see, in order. A restricted child is among them only for an owner or a
  # member with a share on it. Rows are not among them: a table lists its
  # rows through rows_of.
  def children_of(parent)
    return Page.none unless allow?(:view, parent) && view_link.nil?

    children = Page.untrashed.not_rows.where(parent_id: parent&.id).ordered
    return children if member&.owner?

    children.where(restricted: false).or(children.where(id: shares(:view).select(:page_id)))
  end

  # The live pages this member may see whose parent they may not, by title:
  # each is restricted with a share for them, under a page restricted away
  # from them, so the tree cannot reach it ("Shared with you" in the
  # sidebar). One query; the caller limits it.
  def outside_tree
    checked!
    return Page.none unless member&.viewer? && !member.owner?

    Page.live.where(restricted: true, id: shares(:view).select(:page_id))
      .where("pages.parent_id IN (#{HIDDEN_IDS})", hidden_binds(:view)).order(:title, :id)
  end

  # The live rows of a table this member or link may see. Asked once, for
  # the table: rows follow their table, so no row is walked on its own. A
  # view link's rows are its view's, read through Rows::Query.
  def rows_of(table)
    return Page.none unless table&.table? && allow?(:view, table) && view_link.nil?

    table.live_rows
  end

  # The trashed pages this member could edit: what the trash screen lists.
  # A row trashed on its own follows its table.
  def trashed
    checked!
    return Page.none unless member&.editor?
    return Page.trashed if member.owner?

    Page.trashed.where("pages.id NOT IN (#{HIDDEN_IDS})", hidden_binds(:edit))
      .where("pages.kind != 'row' OR pages.parent_id NOT IN (#{HIDDEN_IDS})", hidden_binds(:edit))
  end

  # True once any question has been asked (controllers verify it).
  def checked? = @checked

  private
    # A walk that stopped before the top level (a tree deeper than the walk
    # guard, which Page::Tree::MAX_DEPTH prevents) proves nothing: refuse.
    def whole?(path)
      path.empty? || path.last.parent_id.nil?
    end

    # path is the page and its ancestors, nearest first.
    # memo: share answers already read in this question, by page id.
    def grants?(level, path, memo = {})
      member_grants?(level, path, memo) || link_grants?(level, path) || form_grants?(level, path)
    end

    def member_grants?(level, path, memo)
      return false unless role_allows?(level)
      return true if member.owner?

      decider = path.find(&:restricted?)
      decider.nil? || memo.fetch(decider.id) { memo[decider.id] = shares(level).exists?(page_id: decider.id) }
    end

    # A link views its own page and what is under it, up to the first
    # restricted page below it. The link was found switched on for this request.
    def link_grants?(level, path)
      return false unless level == :view && link
      return view_link.reaches?(path) if view_link

      index = path.index { it.id == link.page_id }
      index.present? && path.first(index).none?(&:restricted?)
    end

    # A public form edits its own table (adds rows), while nothing on the way
    # up is restricted; a row of it, or anything else, is never its to change.
    def form_grants?(level, path)
      return false unless level == :edit && form&.form? && form.public_link?

      path.first&.id == form.table_id && path.none?(&:restricted?)
    end

    def role_allows?(level)
      case level
      when :view then member&.viewer? || false
      when :edit then member&.editor? || false
      end
    end

    # This member's shares that let them in at level (an edit share also lets them view).
    def shares(level)
      return Share.none unless member

      Share.where(member_id: member.id, level: level == :edit ? %w[edit] : Share::LEVELS)
    end

    def hidden_binds(level)
      { member_id: member.id, levels: level == :edit ? %w[edit] : Share::LEVELS }
    end

    # The records holding a blob; a resized image is held through the original.
    def holders_of(blob)
      records = blob.attachments.map(&:record)
      records = records.flat_map { it.is_a?(ActiveStorage::VariantRecord) ? it.blob.attachments.map(&:record) : it }
      records.map { it.is_a?(ActionText::RichText) ? it.record : it }
    end

    # Whether this member may view any of the pages whose ids this SQL finds.
    def sees_any?(ids)
      checked!
      paths = Page.paths_of(ids).select { |path| whole?(path) && path.none?(&:trashed?) }
      deciders = paths.filter_map { |path| path.find(&:restricted?)&.id }
      shared = shares(:view).where(page_id: deciders.presence || [ 0 ]).pluck(:page_id)
      paths.any? { grants?(:view, it, deciders.index_with { |id| id.in?(shared) }) }
    end

    def checked!
      @checked = true
      ActiveSupport::Notifications.instrument("check.access", member_id: member&.id)
    end
end

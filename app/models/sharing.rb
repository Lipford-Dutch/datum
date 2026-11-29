# Changing who may see a page: restricting it to its own list of members or
# opening it again, adding, changing and removing the members on that list,
# and its public link. Only a member who may edit the page may, and never on
# a row (a row follows its table). Each change runs in one IMMEDIATE
# transaction that reads uncached and asks Access about the page as it is
# inside it; once it commits, the live updates are told (Page::Broadcasts).
# Who gets in is decided only by Access; this object only changes the data.
class Sharing
  # A refusal the member can act on; the message is a sentence.
  class Refused < StandardError; end

  attr_reader :member, :page

  def initialize(member, page)
    @member = member
    @page = page
  end

  # The pages at or under :id, walked down through pages (rows have no links).
  PAGES_BELOW = <<~SQL.squish
    WITH RECURSIVE down(id, kind, depth) AS (
      SELECT id, kind, 0 FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, pages.kind, down.depth + 1 FROM pages JOIN down ON pages.parent_id = down.id
      WHERE down.kind = 'page' AND down.depth < #{Page::Tree::WALK_LIMIT}
    )
    SELECT id FROM down
  SQL

  # The public links switched on at page or anywhere under it. A public link
  # is an explicit grant on its own page: restricting the page, or moving it
  # under a restricted page, leaves it on until someone switches it off.
  def self.links_below(page)
    return Share.none if page.row?

    ids = Page.connection.select_values(Page.sanitize_sql([ PAGES_BELOW, { id: page.id } ]))
    Share.links.switched_on.where(page_id: ids).includes(:page)
  end

  # A sentence saying these links are on (:now), stay on (:stays) or will
  # stay on (:will_stay), naming the linked pages member may see and counting
  # the rest; nil when there are none.
  def self.links_sentence(member, links, tense: :stays)
    links = links.to_a
    return if links.empty?

    access = Access.new(member)
    seen, unseen = links.map(&:page).partition { access.allow?(:view, it) }
    places = seen.map(&:name)
    places << "#{unseen.size} other #{"page".pluralize(unseen.size)}" if unseen.any?
    one = links.one?
    state = { now: one ? "is on" : "are on", stays: one ? "stays on" : "stay on", will_stay: "will stay on" }.fetch(tense)
    "The public #{one ? "link" : "links"} on #{places.to_sentence} #{state}: anyone holding #{one ? "it" : "them"} " \
      "can #{"still " unless tense == :now}see #{one ? "that page and what is under it" : "those pages and what is under them"}, " \
      "whoever is on the list."
  end

  # Switches off the links among links on pages member may edit; returns how
  # many stay on because they may not.
  def self.switch_off_links(member, links)
    access = Access.new(member)
    mine, others = links.to_a.partition { access.allow?(:edit, it.page) }
    Share.where(id: mine.map(&:id)).update_all(revoked_at: Time.current) if mine.any?
    others.size
  end

  # What a move of page into parent (nil: the top level) would change about
  # who can see it, as sentences for member; empty when nothing changes.
  def self.move_notice(page, parent, member: Current.member)
    return [] if page.row?

    notes = []
    path = page.self_and_ancestors
    parent_path = parent ? parent.self_and_ancestors : []
    before = path.find(&:restricted?)
    after = path.first.restricted? ? path.first : parent_path.find(&:restricted?)
    if after && after != before
      notes << "#{page.name} will follow the sharing of #{after.name}: only the members it is shared with, and owners, will see it."
    elsif after.nil? && before
      notes << "#{page.name} will no longer be restricted: every member will see it."
    end
    gained = link_pages([ path.first ] + parent_path) - link_pages(path)
    gained.each { notes << "Anyone with the public link of #{it.name} will see it." }
    notes << move_links_notice(page, parent, member: member)
    notes.compact
  end

  # When a move puts page under a different restricted page, the public links
  # at or under it stay on: said in a sentence, or nil.
  def self.move_links_notice(page, parent, member: Current.member)
    return if page.row? || page.self_and_ancestors.first.restricted?

    before = page.self_and_ancestors.find(&:restricted?)
    after = parent&.self_and_ancestors&.find(&:restricted?)
    links_sentence(member, links_below(page)) if after && after != before
  end

  # Before page goes to the top level by itself (a restore whose parent is
  # gone, or a parent deleted for good), it keeps the members it was
  # restricted to, so it never turns open on its own.
  def self.keep_restriction(page)
    decider = page.self_and_ancestors.find(&:restricted?)
    return if decider.nil? || decider == page

    decider.shares.for_members.find_each do |share|
      page.shares.create!(member_id: share.member_id, level: share.level, created_by_id: share.created_by_id)
    end
    page.update_columns(restricted: true)
  end

  # The page whose list decides here: this page, a restricted page above
  # it, or nil when it is open.
  def decider = Access.decider(page)

  def inherited? = decider.present? && decider != page

  # The members on the deciding list, with their shares, by name. A
  # deactivated member's share is listed too: it lets nobody in now, but
  # would again on reactivation, so it stays visible and removable.
  def member_shares
    return Share.none unless decider

    decider.shares.for_members.joins(:member).includes(:member).order("members.name")
  end

  # The public link switched on for this page, if any.
  def link = page.shares.links.switched_on.first

  # The pages whose public link would reach page with this path: from page
  # up to the first restricted page, that one included.
  def self.link_pages(path)
    reach = path.slice_after(&:restricted?).first || []
    Share.links.switched_on.where(page_id: reach.map(&:id)).includes(:page).map(&:page)
  end
  private_class_method :link_pages

  # Gives the page its own list: the list it inherited, if any, and the
  # member restricting it with edit, so they never lock themselves out.
  # Public links at or under it stay on unless switch_off_links (only those
  # on pages the member may edit).
  def restrict(switch_off_links: false)
    change do
      next if page.restricted?

      Sharing.switch_off_links(member, Sharing.links_below(page)) if switch_off_links
      inherited = Access.decider(page)
      inherited&.shares&.for_members&.find_each { put(it.member_id, it.level) }
      put(member.id, "edit") unless member.owner?
      page.update_columns(restricted: true)
    end
  end

  # Takes the page's own list away: it is open again, or follows a
  # restricted page above it.
  def open
    change do
      next unless page.restricted?

      page.shares.for_members.delete_all
      page.update_columns(restricted: false)
    end
  end

  # Adds someone to the page's own list, or changes their level.
  def add(someone, level)
    change do
      own_list!
      raise Refused, "Choose an active member." unless someone.is_a?(Member) && someone.active?
      not_yourself!(someone)
      put(someone.id, level)
    end
  end

  def remove(someone)
    change do
      own_list!
      not_yourself!(someone)
      page.shares.for_members.where(member_id: someone.id).delete_all
    end
  end

  # A new public link, replacing the one switched on now, if any. Returns
  # the share; its token is readable only on it, once.
  def create_link
    change(signal: false) do
      page.shares.links.switched_on.update_all(revoked_at: Time.current)
      Share.new_link(page: page, created_by: member).tap(&:save!)
    end
  end

  def switch_off_link
    change(signal: false) { page.shares.links.switched_on.update_all(revoked_at: Time.current) }
  end

  private
    # signal: who may see the page changed, so once it commits, sidebars
    # reload its branch and open tables check their members again. A public
    # link changes nothing a member sees.
    def change(signal: true)
      raise Refused, "A row follows the sharing of its table." if page.row?

      result = Page.transaction do
        Page.uncached do
          page.reload
          raise Access::Denied, "#{member&.name || "Nobody"} may not share #{page.name}" unless Access.new(member).allow?(:edit, page)

          yield
        end
      end
      page.reload # its path, read before the change, is stale now
      page.signal_sharing_changed if signal
      result
    end

    def put(member_id, level)
      raise Refused, "A member's level is view or edit." unless level.to_s.in?(Share::LEVELS)

      share = page.shares.for_members.find_or_initialize_by(member_id: member_id)
      share.created_by ||= member
      share.update!(level: level.to_s)
    end

    def own_list!
      return if page.restricted?

      raise Refused, decider ? "This page follows the sharing of #{decider.name}. Change it there, or give this page its own list." :
        "This page is open to every member. Restrict it first."
    end

    def not_yourself!(someone)
      return if member.owner? || someone.id != member.id

      raise Refused, "You cannot change your own access. Another member who can edit this page can."
    end
end

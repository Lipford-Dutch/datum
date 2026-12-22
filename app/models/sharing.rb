# Changing who may see a page: restricting it to its own list of members or
# opening it again, adding, changing and removing the members on that list,
# its public link, and for a table its views' public links (#103). Only a member who may edit the page may, and never on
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

  # The public links switched on at page or anywhere under it, a table's
  # view links among them. A public link is an explicit grant on its own
  # page: restricting the page, or moving it under a restricted page, leaves
  # it on until someone switches it off.
  def self.links_below(page)
    return Share.none if page.row?

    ids = Page.connection.select_values(Page.sanitize_sql([ PAGES_BELOW, { id: page.id } ]))
    Share.links.switched_on.where(page_id: ids).includes(:page, :view).order(:page_id, :id)
  end

  # A sentence saying these links are on (:now), stay on (:stays) or will
  # stay on (:will_stay), naming what each shares when member may see its
  # page ("Plans", "the view Open deals of Deals") and counting the rest;
  # nil when there are none.
  def self.links_sentence(member, links, tense: :stays)
    links = links.to_a
    return if links.empty?

    access = Access.new(member)
    seen, unseen = links.partition { access.allow?(:view, it.page) }
    places = seen.map { it.view_link? ? "the view #{it.view.name} of #{it.page.name}" : it.page.name }
    places << "#{unseen.size} other #{"page".pluralize(unseen.size)}" if unseen.any?
    one = links.one?
    state = { now: one ? "is on" : "are on", stays: one ? "stays on" : "stay on", will_stay: "will stay on" }.fetch(tense)
    "The public #{one ? "link" : "links"} on #{places.to_sentence} #{state}: anyone holding #{one ? "it" : "them"} " \
      "can #{"still " unless tense == :now}see #{links_reach(links)}, whoever is on the list."
  end

  # What links let their holders see, said truthfully: a page and what is
  # under it, a view's rows, or both.
  def self.links_reach(links)
    one = links.one?
    if links.none?(&:view_link?) then one ? "that page and what is under it" : "those pages and what is under them"
    elsif links.all?(&:view_link?) then one ? "that view's rows" : "those views' rows"
    else "what each shares"
    end
  end
  private_class_method :links_reach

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

  # Why a view's link is switched off when its view no longer matches the
  # fingerprint kept with it.
  CHANGED = "The view, or a field it filters, sorts or groups by, has changed. Make a new link when the view is right.".freeze

  # #103: a view's link fails closed. After any change to fields (run in its
  # transaction), every live view link whose view no longer matches the
  # fingerprint kept with it (View#link_guard), or can no longer be shared
  # (View#public_link_problem, asked as its maker), is switched off, keeping
  # why for the members who edit the view. It does not depend on knowing
  # which change can widen a link: whatever changed what a view's rows are
  # chosen by, it no longer matches. breaks: what View#fit_to_fields! dropped,
  # by view id, for a more particular reason. Answers the sentences for
  # member: those on tables they may view.
  #
  # tables: the ids of the tables the change touched; only links whose guard
  # was read from one of them are checked (nil: every link, as after a
  # workspace setting changes). Any other is still checked on each request.
  def self.check_view_links(member, breaks: {}, tables: nil)
    access = Access.new(member)
    touched = tables&.map(&:to_s)
    walker = Computed::Sources.new(Access.new(nil)) # one walk of definitions for every link
    makers = Hash.new { |known, maker| known[maker] = Computed::Sources.new(Access.new(maker)) }
    Share.view_links.switched_on.includes(:created_by, view: { table: :fields }).filter_map do |link|
      next if touched && link.view_guard.is_a?(Hash) && (link.guarded_tables & touched).empty?

      view = link.view or next
      reason = off_reason(view, link, breaks[view.id], walker: walker, maker: makers[link.created_by]) or next

      sentence = "The public link on #{view.name} is switched off#{reason}"
      link.update_columns(revoked_at: Time.current, switched_off_reason: sentence, updated_at: Time.current)
      sentence if access.allow?(:view, view.table)
    end
  end

  # ": its filter on Status no longer applies. …" (what the change dropped,
  # when it dropped something), ". It sorts by Lead…" (why the view can no
  # longer be shared), ". The view … has changed. …", or nil while the link
  # still matches.
  def self.off_reason(view, link, breaks, walker:, maker:)
    return ": #{breaks.to_sentence}. Make a new link when the view is right." if breaks.present?

    problem = view.public_link_problem(maker)
    return ". #{problem}" if problem

    ". #{CHANGED}" unless view.link_guard_matches?(link.view_guard, walker: walker)
  end
  private_class_method :off_reason

  # #103: a link whose view no longer matches its fingerprint, found when a
  # visitor opens it (a change no field change announced): switched off in
  # one short write of its own, which never fails the visitor's request
  # (they get the gone page either way).
  def self.switch_off_changed(link)
    sentence = "The public link on #{link.view&.name} is switched off. #{CHANGED}"
    Share.where(id: link.id).switched_on.update_all(revoked_at: Time.current, switched_off_reason: sentence, updated_at: Time.current)
  rescue StandardError => error
    Rails.logger.warn("Could not switch off view link #{link.id}: #{error.class}: #{error.message}")
  end

  # #103: a member saved the view: its link now shows the view as saved,
  # its rows and its fields (View#link_guard, made for the link's maker).
  def self.renew_view_guard(view)
    link = view.live_link or return
    link.update_columns(view_guard: view.link_guard(link.created_by), updated_at: Time.current)
  end

  # #103: a member's change to a shared view (a sort by a person field, a
  # filter on a field its link's maker may not see) can leave it a view
  # that cannot be shared: its live link is switched off, saying why, as
  # when a field change widens it. Answers the sentence, or nil.
  def self.switch_off_unshareable(view)
    link = view.live_link or return
    problem = view.public_link_problem(Computed::Sources.new(Access.new(link.created_by))) or return

    sentence = "The public link on #{view.name} is switched off. #{problem}"
    link.update_columns(revoked_at: Time.current, switched_off_reason: sentence, updated_at: Time.current)
    sentence
  end

  # #103: a field added to a table stays out of every grid view of it with a
  # live public link (a grid shows each field it does not hide), until a
  # member shows it there. Answers the sentence saying so, or nil.
  def self.hide_in_shared_views(field)
    views = field.table.views.select { it.layout == "grid" }
    shared = View.shared_ids(views)
    views = views.select { shared.include?(it.id) }
    return if views.empty?

    views.each { it.update_columns(hidden_fields: (it.hidden_fields + [ field.key ]).uniq, updated_at: Time.current) }
    names = views.map(&:name).to_sentence
    views.one? ? "#{field.name} is hidden in #{names}, which has a public link." : "#{field.name} is hidden in #{names}, which have public links."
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

  # The public link switched on for this page, if any (its own, not a view's).
  def link = page.shares.page_links.switched_on.first

  # The pages whose public link would reach page with this path: from page
  # up to the first restricted page, that one included. A view link reaches
  # only its view's rows, so a move never brings a page under one.
  def self.link_pages(path)
    reach = path.slice_after(&:restricted?).first || []
    Share.page_links.switched_on.where(page_id: reach.map(&:id)).includes(:page).map(&:page)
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
      page.shares.page_links.switched_on.update_all(revoked_at: Time.current)
      Share.new_link(page: page, created_by: member).tap(&:save!)
    end
  end

  def switch_off_link
    change(signal: false) { page.shares.page_links.switched_on.update_all(revoked_at: Time.current) }
  end

  # #103: a new public link for one view of this table, replacing the view's
  # live one, if any; refused with a sentence when the view cannot be shared
  # (View#public_link_problem, asked as this member). Returns the share; its
  # token is readable only on it, once.
  def create_view_link(view)
    change(signal: false) do
      view = page.views.find_by(id: view.id) or raise Refused, "That view was deleted."
      problem = view.public_link_problem(Computed::Sources.new(Access.new(member)))
      raise Refused, problem if problem

      page.shares.view_links.switched_on.where(view_id: view.id).update_all(revoked_at: Time.current)
      Share.new_link(page: page, view: view, created_by: member).tap { it.view_guard = view.link_guard(member) }.tap(&:save!)
    end
  end

  # #103: switches the view's link datum switched off (one with a reason)
  # back on, at the same address, made from the view as it is now and
  # vouched for by this member; refused with a sentence when there is none,
  # a newer link is on, or the view cannot be shared now. A link a member
  # switched off stays off: only a new one replaces it. Returns the share
  # (its token is not known: it was shown once).
  def restore_view_link(view)
    change(signal: false) do
      view = page.views.find_by(id: view.id) or raise Refused, "That view was deleted."
      share = page.shares.view_links.where(view_id: view.id).where.not(revoked_at: nil).where.not(switched_off_reason: nil).order(:revoked_at, :id).last
      raise Refused, "There is no link datum switched off to switch back on." unless share
      raise Refused, "This view has a newer link. Switch that one off first, or keep using it." if view.live_link

      problem = view.public_link_problem(Computed::Sources.new(Access.new(member)))
      raise Refused, problem if problem

      share.update!(revoked_at: nil, switched_off_reason: nil, created_by: member, view_guard: view.link_guard(member))
      share
    end
  end

  # The link restore_view_link would switch back on, if any: for the screens
  # that offer it.
  def self.restorable_view_link(view)
    return if view.live_link

    view.shares.view_links.where.not(revoked_at: nil).where.not(switched_off_reason: nil).order(:revoked_at, :id).last
  end

  def switch_off_view_link(view)
    change(signal: false) { page.shares.view_links.switched_on.where(view_id: view.id).update_all(revoked_at: Time.current) }
  end

  # Forgets why datum switched the view's last link off (the member has read it).
  def dismiss_view_link_notice(view)
    change(signal: false) { page.shares.view_links.where(view_id: view.id).where.not(switched_off_reason: nil).update_all(switched_off_reason: nil) }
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

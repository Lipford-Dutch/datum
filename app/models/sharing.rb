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

  # What a move of page into parent (nil: the top level) would change about
  # who can see it, as sentences for the mover; empty when nothing changes.
  def self.move_notice(page, parent)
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
    notes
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

  # The members on the deciding list, with their shares, by name.
  def member_shares
    return Share.none unless decider

    decider.shares.for_members.joins(:member).merge(Member.active).includes(:member).order("members.name")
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
  def restrict
    change do
      next if page.restricted?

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

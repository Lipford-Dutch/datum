# Saving a page's body. Each save names the body_version it started from; a
# save from an older copy is refused (Stale), so two members editing one page
# never overwrite each other without being told. A body over MAXIMUM_BYTES of
# HTML is refused with a sentence.
#
# A body may refer only to files the saving member may use: ones uploaded in
# their own session, or ones already held by a page they may view. Saving a
# file into a body makes this page hold it, and so shows it to whoever may
# view this page; a reference to a file from a page they cannot see is
# refused with a sentence.
#
# A mention added to a body must name a member who may view the page (M10,
# Mentions); a member newly mentioned is notified (Notifier). An embedded
# view added to a body must be of a table the member may view (M8, Embeds),
# and is stored as its reference alone. What each attachment is, is read
# from what it refers to, never from the tag (Page::Body::Attachments).
module Page::Body
  extend ActiveSupport::Concern

  MAXIMUM_BYTES = 2.megabytes

  # The blob metadata key naming the session a file was uploaded in (FileAccess::Uploads).
  UPLOADED_IN = "uploaded_in_session".freeze

  # Raised when the body changed since the version the save started from.
  class Stale < StandardError
    attr_reader :current_version

    def initialize(current_version)
      @current_version = current_version
      super("Someone else changed this page while you were writing")
    end
  end

  included do
    validate :body_within_limit
  end

  # Saves html as the body if the stored body is still at version. Returns
  # true, or false with errors (too large, or a file the member may not
  # use); raises Stale. The check reads uncached inside the IMMEDIATE
  # transaction, so of two saves from the same version only the first gets
  # through. session: where the save comes from, for the files it may use;
  # member: who is saving (defaults to session&.member; agents pass member
  # with session: nil).
  def update_body(html, version:, session: Current.session, member: session&.member)
    # Refuse an oversized body before parsing it; the validation covers other writers.
    if html.to_s.bytesize > MAXIMUM_BYTES
      errors.add(:base, too_long_message)
      return false
    end
    # Every attachment is decided by what it refers to (Attachments). Only
    # mentions and embeds added here are checked: one already in the body
    # stays even if its member or table is out of reach since.
    attachments = Attachments.new(self, html, session: session, member: member)
    if (refusal = attachments.problem)
      errors.add(:base, refusal)
      return false
    end
    added = attachments.mentions_added
    html = attachments.to_html

    transaction do
      current = self.class.uncached { self.class.where(id: id).pick(:body_version) }
      raise Stale.new(current) unless version.to_s == current.to_s

      self.body = html
      self.body_version = current + 1
      saved = save
      Notifier.new(member).mentioned_in_body(self, added) if saved
      Search::Index.page(self) if saved # M13: in the same transaction
      Event.record!(kind: "page.body_updated", page: self, table: (parent if row?), member: member, payload: { "body_version" => body_version }) if saved
      saved
    end
  end

  private
    def body_within_limit
      return unless rich_text_body&.changed?
      return unless rich_text_body.body.to_html.bytesize > MAXIMUM_BYTES

      errors.add(:base, too_long_message)
    end

    def too_long_message
      "The page is too long to save: over #{MAXIMUM_BYTES / 1.megabyte} MB. Split it into more pages."
    end
end

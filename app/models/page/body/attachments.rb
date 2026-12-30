# What a body being saved may hold. Each attachment is decided by what its
# signed id resolves to, never by an attribute the browser sent: a body may
# hold only a stored file (M2/M9: uploaded in this session, or held by a page
# the member may view), a mention of a member (M10: one who may view the
# page) or an embedded view (M8: of a table the member may view), and each
# new one is checked by its own rule. Anything else (an image from another
# site, HTML pasted as an attachment, a forged or unknown reference) is
# refused with a sentence. A reference already in the stored body whose
# thing was deleted since stays, so the page can still be edited.
#
# The stored tag is normalised (AttachmentTags): it carries the content type
# and address of what it refers to, and an embed keeps its reference alone
# (no table name).
class Page::Body::Attachments
  KINDS = [ ActiveStorage::Blob, Member, View ].freeze

  # Whether page's body could be saved with what this signed id names in it.
  def self.savable?(page, sgid, session:)
    tag = ActionText::HtmlConversion.create_element(ActionText::Attachment.tag_name, { "sgid" => sgid })
    new(page, tag.to_html, session: session).problem.nil?
  end

  def initialize(page, html, session:, member: session&.member)
    @page = page
    @session = session
    @member = member || session&.member
    @fragment = ActionText::Fragment.wrap(html.to_s)
    @nodes = @fragment.find_all(ActionText::Attachment.tag_name)
    @resolved = @nodes.to_h { [ it, AttachmentTags.resolve(it["sgid"]) ] }
  end

  # A sentence refusing the body, or nil.
  def problem
    stored = stored_sgids
    @resolved.each do |node, found|
      next if found.nil? && node["sgid"].present? && stored.include?(node["sgid"])
      return unknown_message unless KINDS.any? { found.is_a?(it) }
    end
    return files_message unless files_usable?

    Mentions.refusal(@page, mentions_added) || Embeds.refusal(@member, of_kind(View) - stored_of_kind(View))
  end

  # The members newly mentioned, to notify once the body is saved.
  def mentions_added = of_kind(Member) - stored_of_kind(Member)

  # The body as it is stored: each tag as datum writes it, and nothing else
  # that loads something (BodyMarkup).
  def to_html
    @resolved.each do |node, found|
      AttachmentTags.write(node, found)
      node.children.remove if found.is_a?(View)
    end
    BodyMarkup.clean(@fragment.source)
    @fragment.to_html
  end

  private
    def of_kind(kind) = @resolved.values.grep(kind).uniq

    def stored_of_kind(kind) = stored ? stored.attachables.grep(kind).uniq : []

    def stored_sgids
      return [] unless stored

      ActionText::Fragment.wrap(stored.to_html).find_all(ActionText::Attachment.tag_name).filter_map { it["sgid"] }
    end

    # The body as it is stored now (not blank?: a body of attachments alone has no text).
    def stored = @page.body&.body

    def files_usable?
      access = Access.new(@member)
      of_kind(ActiveStorage::Blob).all? do |blob|
        uploaded_here = @session && blob.metadata[Page::Body::UPLOADED_IN] == @session.id
        uploaded_here || access.allow_file?(blob, held_only: true)
      end
    end

    def files_message = "This page refers to a file you cannot use here. Remove it, or upload the file again, and save."

    def unknown_message
      "This page holds something datum cannot keep here: images and files must be uploaded, and only members " \
        "and views can be inserted. Remove it, and save."
    end
end

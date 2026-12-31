# The one way comments are written: posted, edited and deleted. Any member
# who may view a page may comment on it (a viewer too: commenting is not
# editing). Only the author edits their comment; the author or an owner
# deletes it. Each write runs in one IMMEDIATE transaction, read uncached,
# that asks Access about the page as it is now, refuses a mention of anyone
# who cannot see the page, notifies (Notifier) and, after commit, signals
# the page's activity panel (Activity::Signal).
class Comments::Write
  MAXIMUM_BYTES = 100.kilobytes

  Result = Data.define(:comment, :problems) do
    def ok? = problems.empty?
  end

  # Whether a comment says nothing: no words and no mention.
  def self.blank?(content)
    content.to_plain_text.strip.empty? && content.attachables.none? { it.is_a?(Member) }
  end

  attr_reader :member

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  def create(page, sent)
    text = AttachmentTags.mentions_only(sent)
    html = AttachmentTags.rewrite(text)
    in_transaction(page) do
      problems = too_long(sent) || check(page, text)
      next Result.new(comment: Comment.new(page: page, body: html), problems: problems) if problems.any?

      comment = Comment.create!(page: page, member: member, body: html)
      notifier.comment_posted(comment, mentioned: Mentions.in(html))
      Event.record!(kind: "comment.created", page: page, table: (page.parent if page.row?), member: member, payload: { "comment_id" => comment.id })
      Result.new(comment: comment, problems: [])
    end
  end

  # Only the author; once it is deleted, a problem says so. A mention added in
  # the edit notifies; one already there does not again.
  def update(comment, sent)
    text = AttachmentTags.mentions_only(sent)
    html = AttachmentTags.rewrite(text)
    in_transaction(comment.page) do
      comment.reload
      deny! unless comment.member_id == member.id
      before = comment.mentioned
      problems = gone(comment) || too_long(sent) || check(comment.page, text, already: before)
      next Result.new(comment: comment.tap { it.body = html }, problems: problems) if problems.any?

      comment.update!(body: html, edited_at: Time.current)
      notifier.mentioned(comment.page, Mentions.in(html) - before, comment: comment)
      Event.record!(kind: "comment.updated", page: comment.page, table: (comment.page.parent if comment.page.row?), member: member, payload: { "comment_id" => comment.id })
      Result.new(comment: comment, problems: [])
    end
  end

  # Whether a comment on page (or comment, being edited) may hold what this
  # signed id names: a mention of someone who can see the page, nothing else.
  def takes?(page, sgid, comment: nil)
    found = AttachmentTags.resolve(sgid)
    found.is_a?(Member) && Mentions.refusal(page, [ found ] - (comment&.mentioned || [])).nil?
  end

  # The author or an owner. The body is removed; the comment keeps its place.
  def delete(comment)
    in_transaction(comment.page) do
      comment.reload
      deny! unless comment.member_id == member.id || member.owner?
      unless comment.deleted?
        comment.body = nil
        comment.update!(deleted_at: Time.current)
        Event.record!(kind: "comment.deleted", page: comment.page, table: (comment.page.parent if comment.page.row?), member: member, payload: { "comment_id" => comment.id })
      end
      Result.new(comment: comment, problems: [])
    end
  end

  private
    attr_reader :access

    def notifier = @notifier ||= Notifier.new(member)

    def deny!
      raise Access::Denied, "#{member&.name || "Nobody"} may not change this comment"
    end

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the page as it is now. The panel is signalled after it commits.
    def in_transaction(page)
      result = Comment.transaction do
        Comment.uncached do
          page.reload
          raise Access::Denied, "#{member&.name || "Nobody"} may not comment on #{page.name}" unless access.allow?(:view, page)

          yield
        end
      end
      Activity::Signal.new(page).send_after_commit if result.ok?
      result
    end

    def gone(comment)
      [ "This comment was deleted, so your changes are not saved. Copy what you want to keep." ] if comment.deleted?
    end

    def too_long(sent)
      [ "The comment is too long to save: over #{MAXIMUM_BYTES / 1.kilobyte} KB." ] if sent.to_s.bytesize > MAXIMUM_BYTES
    end

    # html is the comment before what it may not carry is taken out, so a
    # picture in it is refused rather than left out unsaid. already: members the
    # comment mentioned before an edit, who stay mentioned even if they have lost
    # access since.
    def check(page, html, already: [])
      content = ActionText::Content.new(html)
      return [ "Comments cannot hold files or images." ] if holds_files?(content)
      return [ "Write something before posting." ] if self.class.blank?(content)

      [ Mentions.refusal(page, Mentions.in(html) - already) ].compact
    end

    # Mentions are the only attachments a comment holds.
    def holds_files?(content)
      content.attachables.any? { !it.is_a?(Member) } || content.fragment.find_all("img, video, audio, iframe, embed, object").any?
    end
end

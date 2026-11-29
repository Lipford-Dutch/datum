# Mentions: a member named in a comment or a page body, stored as an Action
# Text attachment that refers to the member (by signed global id), so it
# shows their current name wherever it is read and survives a rename.
# Typing @ offers only the members who may view the page; a mention of anyone
# else is refused when the text is saved, so a copied one cannot be forged in.
module Mentions
  CONTENT_TYPE = "application/vnd.actiontext.mention".freeze
  OFFERED = 20 # members offered at once while typing

  # The members mentioned in html (or rich text), each once.
  def self.in(content)
    html = content.respond_to?(:body) ? content.body&.to_html : content
    ActionText::Content.new(html.to_s).attachables.grep(Member).uniq
  end

  # A sentence refusing the mentions of members who may not view page, or nil.
  def self.refusal(page, members)
    refused = members.reject { it.active? && Access.new(it).allow?(:view, page) }
    return if refused.empty?

    "#{refused.map(&:name).to_sentence} cannot see this page, so they cannot be mentioned here."
  end

  # The members to offer for a mention on page, by name, matching filter.
  def self.offer(page, filter)
    members = Access.members_who_may_view(page).order(:name, :id)
    filter = filter.to_s.strip
    members = members.where("members.name LIKE ? ESCAPE '\\'", "%#{Member.sanitize_sql_like(filter)}%") if filter.present?
    members.limit(OFFERED)
  end
end

# Embedded views: a view of a table placed in a page body, stored as an
# Action Text attachment that refers to the view by signed global id. The
# body holds only that reference (a few hundred bytes), never the table's
# data: each time the page is shown, the view is drawn live for whoever is
# looking, through Access (EmbedsHelper). Its state for a reader:
#   :shown   they may view the table;
#   :gone    the view was deleted, or its table is in the trash;
#   :hidden  they may not view the table ("A table you cannot see").
# A body may add an embed only of a view whose table the saving member may
# view, so a copied reference cannot be pasted in by someone who cannot see
# it (one already in the body stays).
module Embeds
  CONTENT_TYPE = "application/vnd.datum.view".freeze
  PICKER_SIZE = 200 # tables listed at once in the picker

  # The views embedded in html (or rich text), each once.
  def self.in(content)
    html = content.respond_to?(:body) ? content.body&.to_html : content
    return [] unless html.to_s.include?(CONTENT_TYPE)

    ActionText::Content.new(html.to_s).attachables.grep(View).uniq
  end

  def self.any?(content)
    html = content.respond_to?(:body) ? content.body&.to_html : content
    html.to_s.include?(CONTENT_TYPE)
  end

  # The view a stored reference names, or nil when it is gone.
  def self.locate(sgid)
    found = GlobalID::Locator.locate_signed(sgid.to_s, for: ActionText::Attachable::LOCATOR_NAME)
    found if found.is_a?(View)
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def self.state(view, access)
    return :gone unless view&.table&.table?
    return :shown if access.allow?(:view, view.table)
    return :gone if view.table.path.any?(&:trashed?)

    :hidden
  end

  # A sentence refusing embeds the member may not view, or nil.
  def self.refusal(member, views)
    access = Access.new(member)
    return if views.all? { access.allow?(:view, it.table) }

    "This page would show a view of a table you cannot see. Remove it, and save."
  end

  # The body as stored: an embed keeps its reference and nothing else (the
  # editor's copy of how it looked is dropped, so no table name is kept).
  def self.strip(html)
    return html unless html.to_s.include?(CONTENT_TYPE)

    fragment = ActionText::Fragment.wrap(html.to_s)
    fragment.find_all("#{ActionText::Attachment.tag_name}[content-type='#{CONTENT_TYPE}']").each do |node|
      node.remove_attribute("content")
      node.children.remove
    end
    fragment.to_html
  end
end

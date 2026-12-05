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
# it (one already in the body stays). Which attachments are views is read
# from what their signed ids resolve to (Page::Body::Attachments), never
# from the tag's content type.
module Embeds
  CONTENT_TYPE = "application/vnd.datum.view".freeze
  PICKER_SIZE = 200 # tables listed at once in the picker

  # Whether a page's body embeds a view, by what its attachments refer to.
  def self.any?(rich_text)
    return false if rich_text.nil? || rich_text.body.nil?

    rich_text.body.attachables.any?(View) || rich_text.body.to_html.include?(CONTENT_TYPE) # a view deleted since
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
    return :gone if view.table.path.any?(&:trashed?) && access.grants_view?(view.table)

    :hidden
  end

  # A sentence refusing embeds the member may not view, or nil.
  def self.refusal(member, views)
    access = Access.new(member)
    return if views.all? { access.allow?(:view, it.table) }

    "This page would show a view of a table you cannot see. Remove it, and save."
  end
end

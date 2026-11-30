module PagesHelper
  # The question before deleting a page for good. A table's links from other
  # tables go with it, and the fields that read them show an error (M6).
  def trash_warning(page, access: self.access)
    sentence = "Delete #{page.name} and everything under it for good? This cannot be undone."
    return sentence unless page.table?

    links = Fields::Unlink.links_to(page)
    return sentence if links.empty?

    names = Computed::Sources.new(access)
    named = links.map { "#{it.name} in #{names.table_name(it.table)}" }.to_sentence
    "#{sentence} The link #{links.one? ? "field" : "fields"} #{named} will be deleted too, and anything reading them will show an error."
  end

  # Where a sidebar branch loads from: parent's children (nil: the top level), batch by batch.
  def branch_path(parent, batch = nil)
    batch = nil if batch == 1
    parent ? page_children_path(parent, batch: batch) : root_page_children_path(batch: batch)
  end

  # The frame id for one batch of a branch; the first batch is the branch itself.
  def branch_frame_id(parent, batch)
    id = Page::Broadcasts.branch_id(parent)
    batch == 1 ? id : "#{id}_#{batch}"
  end
end

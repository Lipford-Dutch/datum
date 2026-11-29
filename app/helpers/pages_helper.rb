module PagesHelper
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

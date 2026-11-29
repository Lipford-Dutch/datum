# Live updates for the sidebar tree.
#
# A page added, moved, trashed or restored sends one small signal naming each
# branch it left or joined, on a stream every signed-in member's sidebar
# hears. A sidebar with that branch open reloads it through the normal
# endpoint, which asks Access for that member; the signal carries no content,
# so nothing is rendered per member inside the request that made the change.
#
# A rename is sent per member, only to members who may view the page, and
# updates every element marked data-page-name with the page's id.
#
# Rows are not in the sidebar, so they send no branch signals; their values
# go out on their table's stream (Rows::Write).
module Page::Broadcasts
  extend ActiveSupport::Concern

  # The stream every sidebar hears branch signals on.
  TREE_STREAM = :page_tree

  included do
    after_create_commit { signal_branches(parent_id) unless row? }
    after_update_commit :broadcast_tree_changes
  end

  # The DOM id of the list of parent's children in the sidebar (nil: the top level).
  def self.branch_id(parent) = "page_children_#{parent&.id || "root"}"

  # The stream a member's renames arrive on.
  def self.stream_for(member) = [ member, :page_names ]

  private
    def broadcast_tree_changes
      signal_moves unless row?
      self.tree_moved = false
      broadcast_name if saved_change_to_title?
    end

    def signal_moves
      if saved_change_to_parent_id?
        signal_branches(*saved_change_to_parent_id)
      elsif tree_moved || saved_change_to_position? || saved_change_to_trashed_at?
        signal_branches(parent_id)
      end
    end

    # Branches under a page in the trash are open in no sidebar; they get no signal.
    def signal_branches(*parent_ids)
      parent_ids.uniq.each do |parent_id|
        parent = parent_id && Page.find_by(id: parent_id)
        next if parent_id && (parent.nil? || parent.in_trash?)

        Turbo::StreamsChannel.broadcast_action_to TREE_STREAM, action: :reload_branch, target: Page::Broadcasts.branch_id(parent)
      end
    end

    def broadcast_name
      Member.active.find_each do |member|
        next unless Access.new(member).allow?(:view, self)

        Turbo::StreamsChannel.broadcast_action_to Page::Broadcasts.stream_for(member),
          action: :update, targets: "[data-page-name='#{id}']", content: ERB::Util.html_escape(name)
      end
    end
end

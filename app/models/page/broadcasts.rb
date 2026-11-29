# Live updates for the sidebar tree. A page added, renamed, moved, trashed or
# restored re-renders the branches it left and joined in every sidebar whose
# member may see them, rendered for that member (a viewer gets no editing
# controls). Turbo Streams over Action Cable, one stream per member.
module Page::Broadcasts
  extend ActiveSupport::Concern

  included do
    after_create_commit { broadcast_branches(parent_id) }
    after_update_commit :broadcast_tree_changes
  end

  # The DOM id of the list of parent's children in the sidebar (nil: the top level).
  def self.branch_id(parent) = "page_children_#{parent&.id || "root"}"

  # The stream a member's sidebar listens on.
  def self.stream_for(member) = [ member, :page_tree ]

  private
    def broadcast_tree_changes
      if saved_change_to_parent_id?
        broadcast_branches(*saved_change_to_parent_id)
      elsif tree_moved || saved_change_to_position? || saved_change_to_trashed_at?
        broadcast_branches(parent_id)
      end
      self.tree_moved = false
      broadcast_name if saved_change_to_title?
    end

    def broadcast_branches(*parent_ids)
      parents = parent_ids.uniq.filter_map { it.nil? ? :root : Page.find_by(id: it) }
      Member.active.find_each do |member|
        access = Access.new(member)
        parents.each do |parent|
          parent = nil if parent == :root
          next unless access.allow?(:view, parent)

          Turbo::StreamsChannel.broadcast_update_to Page::Broadcasts.stream_for(member),
            target: Page::Broadcasts.branch_id(parent),
            partial: "pages/tree/branch", locals: { parent: parent, access: access }
        end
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

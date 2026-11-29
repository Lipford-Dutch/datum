# Live updates for the sidebar tree.
#
# A page added, moved, trashed or restored, or whose sharing changed, sends
# one small signal naming each branch it left or joined. A branch that is
# open to every member goes out on a stream every signed-in member's sidebar
# hears; a branch under a restricted page goes only to the members who may
# view it (Access.members_who_may_view), on each one's own stream. A sidebar
# with that branch open reloads it through the normal endpoint, which asks
# Access for that member; the signal carries no content, so nothing is
# rendered per member inside the request that made the change.
#
# A rename is sent per member, only to members who may view the page, and
# updates every element marked data-page-name with the page's id.
#
# Rows are not in the sidebar, so they send no branch signals; their values
# go out on their table's stream (Rows::Write). When who may see a table
# changes (a move, the trash, its sharing), its stream is told to check its
# subscribers again (TableChannel), so one who lost access hears no more.
module Page::Broadcasts
  extend ActiveSupport::Concern

  # The stream every sidebar hears branch signals on.
  TREE_STREAM = :page_tree

  # The sidebar group of pages shared with a member under a page they cannot see.
  SHARED_BRANCH = "page_children_shared".freeze

  # The message that tells a table's subscribers to check their access again.
  RECHECK = { event: "access" }.freeze

  # The tables at or under :id, walked down through pages only (a table's
  # children are rows), at most as deep as pages nest.
  TABLES_UNDER = <<~SQL.squish
    WITH RECURSIVE down(id, kind, depth) AS (
      SELECT id, kind, 1 FROM pages WHERE id = :id
      UNION ALL
      SELECT pages.id, pages.kind, down.depth + 1 FROM pages JOIN down ON pages.parent_id = down.id
      WHERE down.kind = 'page' AND down.depth < #{Page::Tree::WALK_LIMIT}
    )
    SELECT id FROM down WHERE kind = 'table'
  SQL

  included do
    after_create_commit { signal_branches(parent_id) unless row? }
    after_update_commit :broadcast_tree_changes
  end

  # The DOM id of the list of parent's children in the sidebar (nil: the top level).
  def self.branch_id(parent) = "page_children_#{parent&.id || "root"}"

  # The stream a member's renames, and branch signals under restricted pages, arrive on.
  def self.stream_for(member) = [ member, :page_names ]

  # Who may see this page changed (its restriction or its list): sidebars
  # showing its branch reload it, and the tables under it check their
  # subscribers again.
  def signal_sharing_changed
    signal_branches(parent_id) unless row?
    signal_shared_group
    recheck_tables
  end

  private
    def broadcast_tree_changes
      signal_moves unless row?
      recheck_tables if !row? && (saved_change_to_parent_id? || saved_change_to_trashed_at?)
      signal_shared_group if restricted? && (saved_change_to_parent_id? || saved_change_to_trashed_at? || saved_change_to_title?)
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

        signal_branch(parent)
      end
    end

    def signal_branch(parent)
      target = Page::Broadcasts.branch_id(parent)
      if parent.nil? || Access.decider(parent).nil?
        Turbo::StreamsChannel.broadcast_action_to TREE_STREAM, action: :reload_branch, target: target
      else
        Access.members_who_may_view(parent).find_each do |member|
          Turbo::StreamsChannel.broadcast_action_to Page::Broadcasts.stream_for(member), action: :reload_branch, target: target
        end
      end
    end

    # Every sidebar's "Shared with you" group reloads through Access; the
    # signal names no page.
    def signal_shared_group
      Turbo::StreamsChannel.broadcast_action_to TREE_STREAM, action: :reload_branch, target: SHARED_BRANCH
    end

    def recheck_tables
      ids = self.class.connection.select_values(self.class.sanitize_sql([ TABLES_UNDER, { id: id } ]))
      Page.where(id: ids).find_each { ActionCable.server.broadcast(Rows::Write.stream(it), RECHECK) }
    end

    def broadcast_name
      Access.members_who_may_view(self).find_each do |member|
        Turbo::StreamsChannel.broadcast_action_to Page::Broadcasts.stream_for(member),
          action: :update, targets: "[data-page-name='#{id}']", content: ERB::Util.html_escape(name)
      end
    end
end

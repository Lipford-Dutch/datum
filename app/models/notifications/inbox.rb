# A member's notifications as the bell and the list show them: only those
# about pages the member may still see (access is asked again here, in SQL,
# because it may have changed since the notification was made), newest
# first, a bounded number at a time.
class Notifications::Inbox
  PER_BATCH = 50

  attr_reader :member

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  # This member's notifications about pages they may see now: a page they
  # may see (Access#visible, one query), or a live row of a table they may see.
  def visible
    allowed = @access.visible.select(:id)
    mine = Notification.where(member_id: member.id).joins(:page)
    mine.where(pages: { id: allowed }).or(mine.where(pages: { kind: "row", trashed_at: nil, parent_id: allowed }))
  end

  def unread_count = visible.unread.count

  # One batch, newest first; before: the id the previous batch ended at.
  def batch(before: nil)
    scope = visible.order(id: :desc).includes(:actor, :page, :comment).limit(PER_BATCH + 1)
    scope = scope.where(id: ...before.to_i) if before.present?
    found = scope.to_a
    [ found.first(PER_BATCH), (found[PER_BATCH - 1].id if found.size > PER_BATCH) ]
  end

  # One of this member's notifications they may still see, or nil.
  def find(id) = visible.find_by(id: id)

  def mark_read(notification)
    Notification.where(id: notification.id, member_id: member.id, read_at: nil).update_all(read_at: Time.current)
    signal_bell
  end

  # Only those the member may still see, as the list and the bell count them.
  def mark_all_read
    Notification.where(id: visible.unread.select(:id)).update_all(read_at: Time.current)
    signal_bell
  end

  private
    # The member's other windows update their bell too.
    def signal_bell
      Turbo::StreamsChannel.broadcast_action_to Notification.stream_for(member), action: :reload_frame, target: Notification::BELL
    end
end

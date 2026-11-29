# The live update for a page's activity panel: once the write commits, a
# small signal naming the panel's list (no content). A panel showing it
# reloads the list through the normal endpoint, which asks Access for that
# member. A page open to every member signals on its own stream; one under a
# restricted page signals each member who may view it on their own stream,
# as the sidebar's branches do (Page::Broadcasts).
class Activity::Signal
  def self.stream(page) = [ page, :activity ]
  def self.list_id(page) = "activity_list_#{page.id}"

  def initialize(page)
    @page = page
  end

  def send_after_commit
    ActiveRecord.after_all_transactions_commit { send_now }
  end

  def send_now
    target = self.class.list_id(@page)
    if Access.decider(@page).nil?
      Turbo::StreamsChannel.broadcast_action_to self.class.stream(@page), action: :reload_frame, target: target
    else
      Access.members_who_may_view(@page).find_each do |member|
        Turbo::StreamsChannel.broadcast_action_to Page::Broadcasts.stream_for(member), action: :reload_frame, target: target
      end
    end
  end
end

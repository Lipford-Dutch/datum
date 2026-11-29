# The member's notifications: the list, 50 at a time, and opening one, which
# marks it read and goes to its page, at the comment when there is one. Only
# notifications about pages the member may still see (Notifications::Inbox).
class NotificationsController < ApplicationController
  def index
    @notifications, @next = inbox.batch(before: params[:before])
  end

  def show
    notification = inbox.find(params[:id]) or return render_not_found
    inbox.mark_read(notification)
    anchor = notification.comment ? helpers.dom_id(notification.comment) : "activity"
    redirect_to page_path(notification.page, anchor: anchor)
  end

  private
    def inbox = @inbox ||= Notifications::Inbox.new(Current.member)
end

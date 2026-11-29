# Marking notifications read: one (with a notification id) or all of them.
class Notifications::ReadingsController < ApplicationController
  def create
    inbox = Notifications::Inbox.new(Current.member)
    if params[:notification_id]
      notification = inbox.find(params[:notification_id]) or return render_not_found
      inbox.mark_read(notification)
    else
      inbox.mark_all_read
    end
    redirect_to notifications_path(before: params[:before].presence), status: :see_other
  end
end

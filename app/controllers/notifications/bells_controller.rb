# The bell in the header, reloaded on its own when the member is notified.
class Notifications::BellsController < ApplicationController
  def show
    render partial: "notifications/bell", locals: { count: Notifications::Inbox.new(Current.member).unread_count }
  end
end

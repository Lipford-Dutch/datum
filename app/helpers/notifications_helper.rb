module NotificationsHelper
  # What a notification says: who did what, on which page.
  def notification_sentence(notification)
    actor = notification.actor&.label || "datum"
    where = notification_page_name(notification.page)
    times = notification.times > 1 ? " #{notification.times} times" : ""
    case notification.kind
    when "mention" then "#{actor} mentioned you#{times} on #{where}"
    when "comment" then "#{actor} commented#{times} on #{where}"
    when "person" then "#{actor} set #{notification_field_name(notification) || "a person field"} to you#{times} on #{where}"
    when "rule" then "#{notification.message.presence || "A rule notified you"} (#{where}#{",#{times}" if times.present?})"
    end
  end

  # A short piece of the comment, or that it was deleted.
  def notification_excerpt(notification)
    comment = notification.comment or return
    comment.deleted? ? Comment::DELETED : comment.body.to_plain_text.squish.truncate(120)
  end

  private
    def notification_page_name(page)
      page.row? ? "#{page.name} in #{page.parent.name}" : page.name
    end

    def notification_field_name(notification)
      key = notification.change&.field_key
      key && notification.page.parent&.fields&.find_by(key: key)&.name
    end
end

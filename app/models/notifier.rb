# The one way notifications are made. A member is notified when they are
# mentioned, when someone comments on a page they commented on or created,
# when a person field is set to them, and (from M12) when a rule says so.
# Never about their own actions, never a member who is deactivated, and
# never about a page they cannot see (asked here, when it is made; the
# inbox asks again when it is shown, because access changes).
#
# Called inside the writer's transaction; after it commits, each new
# notification goes to Delivery and the member's bell is signalled.
class Notifier
  attr_reader :actor

  # actor: the member whose action it is (nil: datum itself, or a rule).
  def initialize(actor)
    @actor = actor
  end

  # A new comment: the members it mentions, then the members who commented
  # on the page before and whoever created the page.
  def comment_posted(comment, mentioned:)
    page = comment.page
    mentioned = notify(mentioned, kind: "mention", page: page, comment: comment).map(&:member)
    earlier = Member.where(id: Comment.where(page_id: page.id).where.not(id: comment.id).select(:member_id)).to_a
    notify((earlier + [ page.created_by ]) - mentioned, kind: "comment", page: page, comment: comment)
  end

  # Members newly mentioned in a comment's edit or a page body.
  def mentioned(page, members, comment: nil)
    notify(members, kind: "mention", page: page, comment: comment)
  end

  # From Rows::Write: person fields set to a member. changes: { key => [old, new] },
  # change_ids: { key => the logged change's id }.
  def people_set(row, fields, changes, change_ids)
    people = fields.select { it.type == "person" }.map(&:key)
    changes.slice(*people).each do |key, (old, new)|
      next if new.nil? || new == old

      notify(Member.where(id: new), kind: "person", page: row, change_id: change_ids[key])
    end
  end

  # For rules (M12): "notify a member" with a message, about page.
  def rule_message(member, page:, message:)
    notify([ member ], kind: "rule", page: page, message: message.to_s.truncate(500))
  end

  private
    # The notifications made: one per member who may see page, other than the actor.
    def notify(members, kind:, page:, comment: nil, change_id: nil, message: nil)
      made = members.to_a.uniq.filter_map do |member|
        next if member.id == actor&.id || !member.active?
        next unless Access.new(member).allow?(:view, page)

        Notification.create!(member: member, kind: kind, page: page, actor: actor,
          comment: comment, change_id: change_id, message: message)
      end
      after_commit(made) if made.any?
      made
    end

    def after_commit(made)
      ActiveRecord.after_all_transactions_commit do
        made.each do |notification|
          Delivery.deliver(notification)
          Turbo::StreamsChannel.broadcast_action_to Notification.stream_for(notification.member),
            action: :reload_frame, target: Notification::BELL
        end
      end
    end
end

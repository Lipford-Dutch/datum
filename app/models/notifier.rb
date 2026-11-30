# The one way notifications are made. A member is notified when they are
# mentioned, when someone comments on a page they commented on or created,
# when a person field is set to them, and (from M12) when a rule says so.
# Never about their own actions, never a member who is deactivated, and
# never about a page they cannot see (asked here, when it is made; the
# inbox asks again when it is shown, because access changes).
#
# A flood collapses: while a member has an unread notification of the same
# kind about the same page, a new one replaces it, counting the times
# ("Sam mentioned you 12 times"), so it moves to the top and stays one row.
# A mention in a page body notifies a member at most once a day per page, so
# removing a mention and adding it back does not notify again.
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
    notify((earlier + [ page.created_by ]).compact - mentioned, kind: "comment", page: page, comment: comment)
  end

  BODY_MENTION_EVERY = 1.day

  # Members newly mentioned in a comment's edit.
  def mentioned(page, members, comment: nil)
    notify(members, kind: "mention", page: page, comment: comment)
  end

  # Members newly mentioned in a page body: each at most once a day per page.
  def mentioned_in_body(page, members)
    recent = Notification.uncached do
      Notification.where(page_id: page.id, kind: "mention", comment_id: nil, member_id: members.map(&:id))
        .where(created_at: BODY_MENTION_EVERY.ago..).pluck(:member_id)
    end
    notify(members.reject { recent.include?(it.id) }, kind: "mention", page: page)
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

  # For rules (M12): "notify a member" with a message, about page, from one
  # run of a rule. Once per run: a run done again after a crash notifies no
  # one twice. It collapses only with an unread one from the same rule.
  def rule_message(member, page:, message:, run:)
    return [] if Notification.uncached { Notification.exists?(rule_run_id: run.id) }

    notify([ member ], kind: "rule", page: page, message: message.to_s.truncate(500), rule_run: run)
  rescue ActiveRecord::RecordNotUnique # the same run, done twice at once
    []
  end

  private
    # The notifications made: one per member who may see page, other than the actor.
    def notify(members, kind:, page:, comment: nil, change_id: nil, message: nil, rule_run: nil)
      made = members.to_a.uniq.filter_map do |member|
        next if member.id == actor&.id || !member.active?
        next unless Access.new(member).allow?(:view, page)

        times = collapse(member, kind, page, rule_run&.rule_id)
        Notification.create!(member: member, kind: kind, page: page, actor: actor,
          comment: comment, change_id: change_id, message: message, times: times, rule_id: rule_run&.rule_id, rule_run_id: rule_run&.id)
      end
      after_commit(made) if made.any?
      made
    end

    # Removes the member's unread notification of this kind about page (for
    # a rule's, from the same rule), if any, and answers how many times the
    # new one stands for. Read uncached, inside the writer's IMMEDIATE
    # transaction, so two at once count both.
    def collapse(member, kind, page, rule_id)
      earlier = Notification.uncached { Notification.unread.find_by(member_id: member.id, kind: kind, page_id: page.id, rule_id: rule_id) }
      return 1 unless earlier

      earlier.delete
      earlier.times + 1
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

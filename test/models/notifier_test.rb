require "test_helper"
require "turbo/broadcastable/test_helper"

# A notification for each trigger, never for the actor, never about a page
# the member cannot see, checked again when the inbox shows them.
class NotifierTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    @page = pages(:handbook) # created by the editor
  end

  test "a mention notifies the member mentioned, and not the author mentioning themself" do
    comment = comment!(members(:viewer), @page, "<p>#{mention(members(:owner))} and #{mention(members(:viewer))}</p>")
    assert_equal [ [ members(:owner), "mention", comment ] ], notified(members(:owner))
    assert_empty notified(members(:viewer))
  end

  test "a comment notifies the page's creator and everyone who commented there before, but not the commenter" do
    comment!(members(:viewer), @page)
    assert_equal [ "comment" ], notified(members(:editor)).map(&:second), "the page's creator"

    second = comment!(members(:owner), @page)
    assert_equal [ [ members(:viewer), "comment", second ] ], notified(members(:viewer))
    assert_equal [ 2 ], Notification.where(member: members(:editor)).pluck(:times), "collapsed while unread"
    assert_empty notified(members(:owner))

    comment!(members(:editor), @page, "<p>#{mention(members(:viewer))}</p>")
    assert_equal %w[comment mention], notified(members(:viewer)).map(&:second), "a mention, not also a comment"
  end

  test "a person field set to a member notifies them, with the change; setting it to oneself does not" do
    jobs = create_jobs_table
    lead = add_field(jobs.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(jobs.roof, { lead.key => members(:editor).id })
    notification = Notification.sole
    assert_equal [ members(:editor), "person", jobs.roof ], [ notification.member, notification.kind, notification.page ]
    assert_equal lead.key, notification.change.field_key

    Rows::Write.new(members(:viewer).tap { it.update!(role: "editor") }).update(jobs.fence, { lead.key => members(:viewer).id })
    assert_equal 1, Notification.count
    Rows::Write.new(members(:owner)).create(jobs.table, { lead.key => members(:viewer).id })
    assert_equal 2, Notification.count, "a new row with a person set notifies too"
  end

  test "no notification for a member who cannot see the page, nor for a deactivated one" do
    Sharing.new(members(:owner), @page).restrict
    comment!(members(:owner), @page, "<p>Note</p>")
    assert_empty notified(members(:editor)), "the creator, restricted away"
    assert_equal 0, Notifier.new(members(:owner)).mentioned(pages(:projects), [ members(:former) ]).size
  end

  test "one for a page later hidden from the member is not shown and not counted" do
    comment!(members(:editor), pages(:projects), "<p>#{mention(members(:viewer))}</p>")
    comment!(members(:editor), @page, "<p>#{mention(members(:viewer))}</p>")
    jobs = create_jobs_table(parent: pages(:projects))
    comment!(members(:editor), jobs.roof, "<p>#{mention(members(:viewer))}</p>")
    inbox = Notifications::Inbox.new(members(:viewer))
    assert_equal 3, inbox.unread_count

    Sharing.new(members(:owner), pages(:projects)).restrict
    assert_equal 1, inbox.unread_count
    assert_equal [ @page ], inbox.batch.first.map(&:page)

    @page.trash
    assert_equal 0, inbox.unread_count
  end

  test "a rule notifies a member with a message through the same object" do
    jobs = create_jobs_table
    rule = create_rule(jobs.table, trigger: "created", action: "notify", notify: "member:#{members(:viewer).id}", message: "x")
    run = RuleRun.create!(rule: rule, row: jobs.roof, state: "running")
    notification = Notifier.new(nil).rule_message(members(:viewer), page: jobs.roof, message: "Roof is done", run: run).sole
    assert_equal [ "rule", "Roof is done", nil ], [ notification.kind, notification.message, notification.actor ]
    assert_empty Notifier.new(nil).rule_message(members(:viewer), page: jobs.roof, message: "Roof is done", run: run), "once per run"
  end

  test "the bell is signalled after the notification commits" do
    signals = capture_turbo_stream_broadcasts(Notification.stream_for(members(:owner))) do
      comment!(members(:viewer), @page, "<p>#{mention(members(:owner))}</p>")
    end
    assert_equal [ [ "reload_frame", Notification::BELL ] ], signals.map { [ it["action"], it["target"] ] }
  end

  test "a flood of mentions collapses into one unread notification that counts them, at the top" do
    other = comment!(members(:viewer), pages(:projects), "<p>#{mention(members(:owner))}</p>")
    last = nil
    30.times { last = comment!(members(:editor), @page, "<p>#{mention(members(:owner))}</p>") }
    flood = Notification.where(member: members(:owner), page: @page, kind: "mention")
    assert_equal 1, flood.count
    assert_equal [ 30, last ], [ flood.sole.times, flood.sole.comment ]
    assert_equal [ @page, pages(:projects) ], Notifications::Inbox.new(members(:owner)).batch.first.map(&:page)
    assert_equal 1, Notification.where(comment: other).sole.times

    Notifications::Inbox.new(members(:owner)).mark_all_read
    comment!(members(:editor), @page, "<p>#{mention(members(:owner))}</p>")
    assert_equal [ 1 ], flood.unread.pluck(:times), "once read, the next one starts again"
  end

  test "a mention in a page body notifies a member at most once a day for that page" do
    Current.session = members(:editor).sessions.create!
    with = "<p>For #{mention(members(:viewer))}</p>"
    assert @page.update_body(with, version: 0)
    assert @page.update_body("<p>For no one</p>", version: 1)
    assert @page.update_body(with, version: 2)
    assert_equal 1, Notification.where(member: members(:viewer)).count

    travel 25.hours do
      assert @page.update_body("<p>Gone</p>", version: 3)
      assert @page.update_body(with, version: 4)
      assert_equal 2, Notification.where(member: members(:viewer)).sum(:times)
    end
  ensure
    Current.reset
  end

  test "mark all read leaves alone what the member can no longer see" do
    comment!(members(:editor), pages(:projects), "<p>#{mention(members(:viewer))}</p>")
    comment!(members(:editor), @page, "<p>#{mention(members(:viewer))}</p>")
    Sharing.new(members(:owner), pages(:projects)).restrict
    Notifications::Inbox.new(members(:viewer)).mark_all_read
    assert_equal [ pages(:projects) ], Notification.where(member: members(:viewer)).unread.map(&:page)
  end

  test "mark read and mark all read" do
    comment!(members(:viewer), @page, "<p>#{mention(members(:owner))}</p>")
    comment!(members(:viewer), pages(:projects), "<p>#{mention(members(:owner))}</p>")
    inbox = Notifications::Inbox.new(members(:owner))
    inbox.mark_read(inbox.batch.first.first)
    assert_equal 1, inbox.unread_count
    inbox.mark_all_read
    assert_equal 0, inbox.unread_count
  end

  test "notifications older than 90 days are removed, each on its own" do
    comment!(members(:viewer), @page, "<p>#{mention(members(:owner))}</p>")
    old = comment!(members(:viewer), pages(:projects), "<p>#{mention(members(:owner))}</p>")
    Notification.where(comment: old).update_all(created_at: 91.days.ago)
    RemoveOldNotificationsJob.perform_now
    assert_equal 1, Notification.where(member: members(:owner)).count
    assert_not Notification.exists?(comment_id: old.id)
  end

  private
    def notified(member)
      Notification.where(member: member).order(:id).map { [ it.member, it.kind, it.comment ] }
    end
end

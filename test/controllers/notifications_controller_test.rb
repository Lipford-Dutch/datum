require "test_helper"

# The bell, the list, opening a notification, and marking read.
class NotificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table(members(:editor))
    @comment = comment!(members(:editor), @jobs.roof, "<p>Can you look, #{mention(members(:owner))}?</p>")
  end

  test "the bell shows the unread count, and the notification links to the row at the comment" do
    sign_in_as members(:owner)
    get root_path
    assert_select "#notification_bell .bell__count", "1"
    assert_select "#notification_bell a[aria-label='Notifications, 1 unread']"

    get notifications_path
    assert_select ".notification--unread .notification__link", "Eddie Editor mentioned you on Roof in Jobs"
    assert_select ".notification__excerpt", "Can you look, @Olive Owner?"

    get notification_path(Notification.sole)
    assert_redirected_to page_path(@jobs.roof, anchor: "comment_#{@comment.id}")
    get notifications_bell_path
    assert_select ".bell__count", 0
  end

  test "a collapsed notification says how many times" do
    2.times { comment!(members(:editor), @jobs.roof, "<p>#{mention(members(:owner))}</p>") }
    sign_in_as members(:owner)
    get notifications_path
    assert_select ".notification__link", "Eddie Editor mentioned you 3 times on Roof in Jobs"
  end

  test "mark one read, and mark all read" do
    comment!(members(:editor), @jobs.fence, "<p>#{mention(members(:owner))}</p>")
    sign_in_as members(:owner)
    post notification_reading_path(Notification.first)
    assert_redirected_to notifications_path
    assert_equal 1, Notifications::Inbox.new(members(:owner)).unread_count
    post notifications_reading_path
    assert_equal 0, Notifications::Inbox.new(members(:owner)).unread_count
  end

  test "a notification about a page now hidden is neither listed nor opened, nor someone else's" do
    Sharing.new(members(:editor), @jobs.table).restrict
    members(:viewer).update!(role: "owner")
    members(:owner).update!(role: "editor")
    sign_in_as members(:owner)
    get notifications_path
    assert_select ".notification", 0
    get notification_path(Notification.sole)
    assert_response :not_found

    sign_in_as members(:viewer)
    get notification_path(Notification.sole)
    assert_response :not_found
  end
end

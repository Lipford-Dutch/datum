require "test_helper"

# A table's stream is open to members who may view the table, and no one else.
class TableChannelTest < ActionCable::Channel::TestCase
  setup do
    @jobs = create_jobs_table
  end

  test "a member who may view the table hears its stream" do
    stub_connection current_member: members(:viewer)
    subscribe table_id: @jobs.table.id
    assert subscription.confirmed?
    assert_has_stream Rows::Write.stream(@jobs.table)
  end

  test "a former member, a page that is not a table, and a table in the trash are refused" do
    stub_connection current_member: members(:former)
    subscribe table_id: @jobs.table.id
    assert subscription.rejected?

    stub_connection current_member: members(:owner)
    subscribe table_id: pages(:handbook).id
    assert subscription.rejected?

    @jobs.table.trash
    subscribe table_id: @jobs.table.id
    assert subscription.rejected?
  end
end

# When who may see a table changes, each open subscription asks Access again:
# a member whose share was removed hears nothing more from it.
class TableChannelSharingTest < ActionCable::Channel::TestCase
  include CableTestHelper

  tests TableChannel

  setup do
    @projects = pages(:projects)
    @jobs = create_jobs_table(parent: @projects)
    @sharing = Sharing.new(members(:owner), @projects)
    @sharing.restrict
    @sharing.add(members(:viewer), "view")
    @stream = Rows::Write.stream(@jobs.table)
  end

  test "a member whose share is removed while subscribed receives no further events for the table" do
    subscription = subscribe_delivering(TableChannel, members(:viewer), table_id: @jobs.table.id)
    assert subscription.confirmed?

    relay_broadcasts(subscription, @stream) { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "1" }) }
    assert_equal [ "changed" ], events_sent(subscription)

    relay_broadcasts(subscription, @stream) { @sharing.remove(members(:viewer)) }
    assert_empty subscription.streams
    relay_broadcasts(subscription, @stream) { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "2" }) }
    assert_equal [ "changed", "closed" ], events_sent(subscription),
      "one closed signal for the grid, then nothing after the share was removed, and no recheck passed on"
  end

  test "a member who still may see the table keeps hearing it after a recheck" do
    subscription = subscribe_delivering(TableChannel, members(:owner), table_id: @jobs.table.id)

    relay_broadcasts(subscription, @stream) { @sharing.remove(members(:viewer)) }
    relay_broadcasts(subscription, @stream) { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "3" }) }
    assert_equal [ "changed" ], events_sent(subscription)
  end

  test "a member without a share cannot subscribe" do
    stub_connection current_member: members(:editor)
    subscribe table_id: @jobs.table.id
    assert subscription.rejected?
  end
end

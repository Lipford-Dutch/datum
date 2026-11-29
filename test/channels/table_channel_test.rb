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
  tests TableChannel

  # What the pubsub does: hands each message on a stream to the
  # subscription's handler, decoded, while it still streams from it.
  module Delivery
    def stream_from(broadcasting, callback = nil, coder: nil, &block)
      (@handlers ||= {})[broadcasting] = [ callback || block, coder ]
      super
    end

    def deliver(broadcasting, message)
      handler, coder = @handlers[broadcasting]
      return unless handler && streams.include?(broadcasting)

      encoded = ActiveSupport::JSON.encode(message)
      handler.call(coder ? coder.decode(encoded) : encoded)
    end
  end

  setup do
    @projects = pages(:projects)
    @jobs = create_jobs_table(parent: @projects)
    @sharing = Sharing.new(members(:owner), @projects)
    @sharing.restrict
    @sharing.add(members(:viewer), "view")
    @stream = Rows::Write.stream(@jobs.table)
  end

  test "a member whose share is removed while subscribed receives no further events for the table" do
    stub_connection current_member: members(:viewer)
    subscribe_delivering table_id: @jobs.table.id
    assert subscription.confirmed?

    relay_broadcasts { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "1" }) }
    assert_equal [ "changed" ], transmissions.map { it["event"] }

    relay_broadcasts { @sharing.remove(members(:viewer)) }
    assert_empty subscription.streams
    relay_broadcasts { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "2" }) }
    assert_equal [ "changed" ], transmissions.map { it["event"] }, "nothing after the share was removed, and no recheck passed on"
  end

  test "a member who still may see the table keeps hearing it after a recheck" do
    stub_connection current_member: members(:owner)
    subscribe_delivering table_id: @jobs.table.id

    relay_broadcasts { @sharing.remove(members(:viewer)) }
    relay_broadcasts { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "3" }) }
    assert_equal [ "changed" ], transmissions.map { it["event"] }
  end

  test "a member without a share cannot subscribe" do
    stub_connection current_member: members(:editor)
    subscribe table_id: @jobs.table.id
    assert subscription.rejected?
  end

  private
    # As ActionCable::Channel::TestCase#subscribe, with Delivery on the subscription.
    def subscribe_delivering(params)
      @subscription = TableChannel.new(connection, "{}", params.with_indifferent_access)
      @subscription.singleton_class.include(ActionCable::Channel::ChannelStub)
      @subscription.singleton_class.prepend(Delivery)
      @subscription.subscribe_to_channel
    end

    # Runs the block and hands what it broadcast on the table's stream to the subscription.
    def relay_broadcasts
      before = broadcasts(@stream).size
      yield
      broadcasts(@stream).drop(before).each { subscription.deliver(@stream, ActiveSupport::JSON.decode(it)) }
    end
end

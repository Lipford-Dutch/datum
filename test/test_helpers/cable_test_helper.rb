require "action_cable/channel/test_case"

# Subscribing to a channel in a test and handing it what the pubsub would:
# ActionCable's own test stub records streams but drops their handlers, so a
# message broadcast to a stream never reaches the subscription. Here it does.
module CableTestHelper
  # Keeps each stream's handler, as the real pubsub does.
  module Delivery
    def stream_from(broadcasting, callback = nil, coder: nil, &block)
      (@handlers ||= {})[broadcasting] = [ callback || block, coder ]
      super
    end

    # What the pubsub does with a message on broadcasting, while the
    # subscription still streams from it.
    def deliver(broadcasting, message)
      handler, coder = @handlers&.dig(broadcasting)
      return unless handler && streams.include?(broadcasting)

      encoded = ActiveSupport::JSON.encode(message)
      handler.call(coder ? coder.decode(encoded) : encoded)
    end
  end

  # A confirmed or rejected subscription to channel_class for member.
  def subscribe_delivering(channel_class, member, params)
    connection = ActionCable::Channel::ConnectionStub.new(current_member: member)
    channel_class.new(connection, "{}", params.with_indifferent_access).tap do |subscription|
      subscription.singleton_class.include(ActionCable::Channel::ChannelStub)
      subscription.singleton_class.prepend(Delivery)
      subscription.subscribe_to_channel
    end
  end

  # The events of the messages a subscription has passed on to its browser.
  def events_sent(subscription)
    subscription.connection.transmissions.filter_map { it["message"]&.dig("event") }
  end

  # Runs the block and hands what it broadcast on each stream to subscription.
  def relay_broadcasts(subscription, *streams)
    before = streams.to_h { [ it, broadcasts(it).size ] }
    yield
    streams.each do |stream|
      broadcasts(stream).drop(before[stream]).each { subscription.deliver(stream, ActiveSupport::JSON.decode(it)) }
    end
  end
end

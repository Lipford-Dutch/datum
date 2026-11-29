require "test_helper"

# What a member may see can drop while they have a table open; their open
# subscription asks Access again and hears nothing more.
class AccessRecheckTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  include CableTestHelper

  setup do
    @second = Member.create!(name: "Sam Second", email: "sam@example.com", password: SessionTestHelper::PASSWORD, role: "owner")
    @jobs = create_jobs_table(parent: pages(:projects))
    Sharing.new(members(:owner), pages(:projects)).restrict # no one on the list: owners only
    @stream = Rows::Write.stream(@jobs.table)
  end

  test "an owner demoted on the members page stops receiving a restricted table's rows" do
    subscription = subscribe_delivering(TableChannel, @second, table_id: @jobs.table.id)
    assert subscription.confirmed?
    streams = [ @stream, @second.access_stream ]

    relay_broadcasts(subscription, *streams) { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "1" }) }
    assert_equal [ "changed" ], events_sent(subscription)

    sign_in_as members(:owner)
    relay_broadcasts(subscription, *streams) { patch member_path(@second), params: { member: { role: "editor" } } }
    assert_equal "editor", @second.reload.role
    assert_empty subscription.streams

    relay_broadcasts(subscription, *streams) { Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "2" }) }
    assert_equal [ "changed", "closed" ], events_sent(subscription), "one closed signal for the grid, then nothing after the role change"

    sign_out
    sign_in_as @second
    get page_rows_path(@jobs.table, format: :json)
    assert_response :not_found
  end

  test "a role change that keeps the member in leaves their subscription open" do
    Sharing.new(members(:owner), pages(:projects)).add(members(:editor), "view")
    subscription = subscribe_delivering(TableChannel, members(:editor), table_id: @jobs.table.id)

    sign_in_as members(:owner)
    relay_broadcasts(subscription, @stream, members(:editor).access_stream) do
      patch member_path(members(:editor)), params: { member: { role: "viewer" } }
    end
    assert_includes subscription.streams, @stream
  end
end

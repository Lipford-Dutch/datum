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

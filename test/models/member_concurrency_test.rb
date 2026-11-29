require "test_helper"

# Two requests at once, each on its own database connection. Not inside a
# test transaction, so each thread really commits; it cleans up after itself.
class MemberConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @first = members(:owner)
    @second = members(:editor)
    @second.update!(role: "owner")
  end

  teardown do
    Session.delete_all
    Invite.delete_all
    Member.where(email: "joiner@example.com").delete_all
    members(:owner).update_columns(role: "owner", deactivated_at: nil)
    members(:editor).update_columns(role: "editor", deactivated_at: nil)
  end

  test "two owners demoting each other at once leave one active owner" do
    results = at_once(
      -> { Member.find(@first.id).change_role("editor") },
      -> { Member.find(@second.id).change_role("editor") }
    )

    assert_equal [ false, true ], results.sort_by { it ? 1 : 0 }
    assert_equal 1, Member.active.owners.count
  end

  test "two owners deactivating each other at once leave one active owner" do
    results = at_once(-> { Member.find(@first.id).deactivate }, -> { Member.find(@second.id).deactivate })

    assert_equal 1, results.count(true)
    assert_equal 1, Member.active.owners.count
  end

  test "an invite accepted twice at once makes one member" do
    invite = Invite.create!(role: "viewer", created_by: @first)
    details = { name: "Joiner", email: "joiner@example.com", password: "correct horse battery", password_confirmation: "correct horse battery" }
    accept = lambda do
      Invite.find(invite.id).accept(**details).persisted?
    rescue OneTimeLink::Unusable
      false
    end

    assert_equal 1, at_once(accept, accept).count(true)
    assert_equal 1, Member.where(email: "joiner@example.com").count
  end

  private
    # Runs each block in its own thread, released together.
    def at_once(*blocks)
      gate = Queue.new
      threads = blocks.map do |block|
        Thread.new do
          gate.pop
          ActiveRecord::Base.connection_pool.with_connection { block.call }
        end
      end
      blocks.size.times { gate << :go }
      threads.map(&:value)
    end
end

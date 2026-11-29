require "test_helper"

# Requests at once through the whole stack (query cache on, as in a server),
# each on its own thread and connection. Not inside a test transaction, so
# each request really commits; teardown puts the fixtures back.
class ConcurrentRequestsTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  OWNER = { name: "Ann Owner", password: "correct horse battery", password_confirmation: "correct horse battery" }.freeze

  teardown do
    [ Session, Invite, PasswordReset, Member ].each(&:delete_all)
    ActiveRecord::FixtureSet.reset_cache
    ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members])
  end

  test "four setups at once on a fresh install create one owner" do
    [ Session, Invite, PasswordReset, Member ].each(&:delete_all)

    statuses = at_once(4) do |i|
      browser = open_session
      browser.post setup_path, params: { member: OWNER.merge(email: "owner#{i}@example.com") }
      browser.response.status
    end

    assert_equal 1, Member.count, "statuses: #{statuses.inspect}"
    assert_equal [ 302 ], statuses.uniq - [ 404 ]
  end

  test "two owners demoting each other at once through the members page leave one active owner" do
    first, second = members(:owner), members(:editor)
    second.update!(role: "owner")
    browsers = [ first, second ].map do |member|
      open_session.tap { it.post session_path, params: { email: member.email, password: SessionTestHelper::PASSWORD } }
    end
    targets = [ second, first ]

    at_once(2) { |i| browsers[i].patch member_path(targets[i]), params: { member: { role: "editor" } } }

    assert_equal 1, Member.active.owners.count
  end

  private
    def at_once(count)
      gate = Queue.new
      threads = count.times.map do |i|
        Thread.new do
          gate.pop
          Rails.application.executor.wrap { yield i }
        end
      end
      count.times { gate << :go }
      threads.map(&:value)
    end
end

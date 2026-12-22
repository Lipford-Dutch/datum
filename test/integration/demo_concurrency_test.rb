require "test_helper"

# M15: two clicks on "Start with a sample workspace" at once, each its own
# request on its own thread and connection, committing for real: one sample
# workspace is built, and it can be removed.
class DemoConcurrencyTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  # Holds a build inside its long transaction, its rows not yet made, until
  # the test lets it go: the moment a second build arrives.
  module Held
    mattr_accessor :inside, :go

    def build
      if (inside = Held.inside)
        Held.inside = nil
        inside << true
        Held.go.pop
      end
      super
    end
  end
  Demo::Rows.prepend(Held)

  # Everything these requests committed goes, then the fixtures come back.
  teardown do
    ActionText::RichText.delete_all
    Page.update_all(parent_id: nil)
    [ Notification, RuleRun, Rule, Change, Link, BulkTask, Session, Field, View, Page, Workspace ].each(&:delete_all)
    ActiveRecord::Base.connection.execute("DELETE FROM search_index")
    ActiveRecord::FixtureSet.reset_cache
    ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members pages])
  end

  test "two builds at once make one sample workspace, which is then removed whole" do
    browsers = 2.times.map do
      open_session.tap { it.post session_path, params: { email: members(:owner).email, password: SessionTestHelper::PASSWORD } }
    end

    statuses = at_once(2) do |i|
      browsers[i].post demo_path
      [ browsers[i].response.status, browsers[i].flash[:alert] ]
    end

    assert_equal 1, Page.where(title: "Welcome", parent_id: nil).count, "statuses: #{statuses.inspect}"
    assert_equal 3, Page.where(kind: "table", title: %w[Customers Deals Tasks]).count
    assert_includes statuses.map(&:last), Demo::ALREADY
    assert Demo::Removal.new(members(:owner)).remove.ok?
    assert_equal 0, Page.where(title: %w[Welcome Customers Deals Tasks]).count
  end

  test "a build that arrives while another holds its transaction answers already here at once, not busy" do
    Held.inside = Queue.new
    Held.go = Queue.new
    first = Thread.new { Rails.application.executor.wrap { Demo.new(members(:owner)).build.id } }
    Held.inside.pop

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    second = Thread.new do
      Rails.application.executor.wrap { Demo.new(members(:owner)).build }
    rescue => error
      error
    end.value
    waited = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    Held.go << :go

    assert_instance_of Demo::Refused, second
    assert_equal Demo::ALREADY, second.message
    assert_operator waited, :<, 2, "the second build does not wait for the first"
    assert first.value
    assert_equal 1, Page.where(title: "Welcome", parent_id: nil).count
  ensure
    Held.inside = nil
    Held.go&.<< :go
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

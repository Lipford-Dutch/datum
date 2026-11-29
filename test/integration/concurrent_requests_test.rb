require "test_helper"

# Requests at once through the whole stack (query cache on, as in a server),
# each on its own thread and connection. Not inside a test transaction, so
# each request really commits; teardown puts the fixtures back.
class ConcurrentRequestsTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  OWNER = { name: "Ann Owner", password: "correct horse battery", password_confirmation: "correct horse battery" }.freeze

  teardown do
    ActionText::RichText.delete_all
    Page.update_all(parent_id: nil)
    [ Session, Invite, PasswordReset, Change, Field, View, Page, Member ].each(&:delete_all)
    ActiveRecord::FixtureSet.reset_cache
    ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members pages])
  end

  test "four setups at once on a fresh install create one owner" do
    [ Session, Invite, PasswordReset, View, Page, Member ].each(&:delete_all)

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

  test "members reordering and adding pages at once keep one order with no duplicate positions" do
    parent = pages(:handbook)
    children = 6.times.map { Page.add(parent: parent, created_by: members(:owner), title: "Child #{it}") }
    browsers = 6.times.map do |i|
      member = members(i.even? ? :owner : :editor)
      open_session.tap { it.post session_path, params: { email: member.email, password: SessionTestHelper::PASSWORD } }
    end

    statuses = at_once(6) do |i|
      if i == 5
        browsers[i].post pages_path, params: { parent_id: parent.id }
      else
        # Each moves a different child before the first one, at the same moment.
        browsers[i].patch page_move_path(children[i + 1]), params: { parent_id: parent.id, before_id: "first" }, as: :json
      end
      browsers[i].response.status
    end

    assert_equal [ 204, 204, 204, 204, 204, 302 ], statuses
    positions = parent.children.reload.map(&:position)
    assert_equal positions.uniq, positions, "no two siblings share a position"
    assert_equal 7, positions.size
    assert_equal positions.sort, positions
  end

  test "members saving different fields of one row at once, from the same page load, both keep their change" do
    jobs = create_jobs_table
    notes = add_field(jobs.table, "Notes", "text")
    edits = [ [ :owner, { jobs.price.key => "1500" } ], [ :editor, { jobs.status.key => jobs.done } ],
              [ :owner, { notes.key => "Check the gutters" } ] ]
    browsers = edits.map do |member, _|
      open_session.tap { it.post session_path, params: { email: members(member).email, password: SessionTestHelper::PASSWORD } }
    end
    expected = jobs.roof.values.to_json
    # Each form sends every field as the member saw it, with their one change.
    forms = edits.map { |_, change| jobs.roof.values.merge(change) }

    statuses = at_once(3) do |i|
      browsers[i].patch page_values_path(jobs.roof), params: { values: forms[i], expected: expected }
      browsers[i].response.status
    end

    assert_equal [ 302 ], statuses.uniq
    values = Page.find(jobs.roof.id).values
    assert_equal [ 1500, jobs.done, "Check the gutters" ], values.values_at(jobs.price.key, jobs.status.key, notes.key)
    assert_equal 1, Change.where(page: jobs.roof, field_key: notes.key).count
    assert_equal 2, Change.where(page: jobs.roof, field_key: jobs.price.key).count, "added, then changed once"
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

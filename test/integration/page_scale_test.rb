require "test_helper"

# A workspace with thousands of pages stays quick: what is live is found by
# walking only the trash, and home reads ten rows.
class PageScaleTest < ActionDispatch::IntegrationTest
  BOUND = 1.0 # seconds of this process's processor time (M15: not the wall clock, which a busy machine stretches); the quadratic version took 2 to 2.6 s

  setup do
    now = Time.current
    owner = members(:owner).id
    tops = Page.insert_all(60.times.map { { title: "Top #{it}", position: it + 10, created_by_id: owner, created_at: now, updated_at: now } }, returning: :id).rows.flatten
    rows = tops.each_with_index.flat_map do |top, t|
      100.times.map { { parent_id: top, title: "Page #{t}-#{it}", position: it, created_by_id: owner, created_at: now, updated_at: now - it.minutes } }
    end
    Page.insert_all(rows)
    Page.where(id: tops.first(3)).update_all(trashed_at: now) # 300 pages in the trash, by being under these
    assert_operator Page.count, :>=, 6_000
  end

  test "counting the live pages of 6,000 stays under a second" do
    count = nil
    elapsed = seconds { count = Page.live.count }

    assert_equal Page.count - 304, count # the 3 trashed tops, their 300 pages and Old notes
    assert_operator elapsed, :<, BOUND, "Page.live.count took #{elapsed.round(2)} s"
    puts "Page.live.count: #{(elapsed * 1000).round} ms" if ENV["SHOW_TIMES"]
  end

  test "home with 6,000 pages answers in under a second" do
    sign_in_as members(:viewer)
    get root_path
    elapsed = seconds { get root_path }

    assert_response :success
    assert_select "main .list__item", 10
    assert_operator elapsed, :<, BOUND, "home took #{elapsed.round(2)} s"
  end

  private
    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end
end

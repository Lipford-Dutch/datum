require "test_helper"

# Sharing stays quick with thousands of pages in a deep tree: every list a
# member sees is answered in a bounded number of queries, never one per page,
# and the walk that finds what a member cannot see uses the indexes.
class SharingScaleTest < ActionDispatch::IntegrationTest
  TREES = 10
  DEPTH = Page::Tree::MAX_DEPTH - 1 # each tree is a chain this deep, from the top level
  WIDE = 17                         # with this many leaf pages at every level
  BOUND = 1.0                       # seconds of this process's processor time (M15: not the wall clock, which a busy machine stretches)

  setup do
    owner = members(:owner).id
    now = Time.current
    @chains = TREES.times.map do |tree|
      parent = nil
      DEPTH.times.map do |level|
        id = Page.insert_all!([ { parent_id: parent, title: "Tree #{tree} level #{level}", position: 100 + tree, created_by_id: owner,
                                  created_at: now, updated_at: now - level.minutes } ]).rows.first.first
        Page.insert_all!(WIDE.times.map { { parent_id: id, title: "Leaf #{tree}-#{level}-#{it}", position: it + 1, created_by_id: owner, created_at: now, updated_at: now } })
        parent = id
      end
    end
    assert_operator Page.count, :>=, 5_000

    # Half the trees are restricted at the top, the editor on two of them;
    # every tree is restricted again halfway down, the editor on none of those.
    @chains.each_with_index do |chain, tree|
      restrict(chain.first, editor: tree < 2) if tree.even?
      restrict(chain[DEPTH / 2], editor: false)
    end
    Page.where(parent_id: @chains.flatten, position: 1).update_all(trashed_at: now) # a leaf at every level
  end

  test "home, the sidebar and the trash take a bounded number of queries for a member with restrictions" do
    access = Access.new(members(:editor))
    deep = Page.find(@chains[1][DEPTH / 2 - 1])

    home = queries { access.visible.recently_edited.limit(10).to_a }
    branch = queries { access.children_of(deep).to_a }
    top = queries { access.children_of(nil).to_a }
    trash = queries { access.trashed.to_a }
    shared = queries { access.outside_tree.limit(Page::BRANCH_SIZE).to_a }

    assert_operator home, :<=, 1, "home"
    assert_operator branch, :<=, 3, "a branch 14 levels down: the walk up, the share, the children"
    assert_operator top, :<=, 1, "the top level"
    assert_operator trash, :<=, 1, "the trash"
    assert_operator shared, :<=, 1, "shared with you"
  end

  test "the lists agree with the one-page answers" do
    access = Access.new(members(:editor))
    visible = access.visible.pluck(:id).to_set
    sample = Page.where(id: @chains.flatten).or(Page.where(parent_id: @chains.map(&:last))).to_a
    sample.each { assert_equal access.allow?(:view, it), visible.include?(it.id), it.title }
    assert_operator visible.size, :>, 100
    assert_operator Page.count - visible.size, :>, 2_000
  end

  test "home and a deep sidebar branch answer in under a second over HTTP" do
    sign_in_as members(:editor)
    get root_path
    elapsed = seconds { get root_path }
    assert_response :success
    assert_operator elapsed, :<, BOUND, "home took #{elapsed.round(2)} s"
    puts "home: #{(elapsed * 1000).round} ms" if ENV["SHOW_TIMES"]

    elapsed = seconds { get page_children_path(@chains[0][DEPTH / 2 - 1]) }
    assert_response :success
    assert_operator elapsed, :<, BOUND, "the branch took #{elapsed.round(2)} s"
    puts "a branch 14 levels down: #{(elapsed * 1000).round} ms" if ENV["SHOW_TIMES"]
  end

  test "the walk for what a member cannot see reads only restricted pages and children by index" do
    sql = "EXPLAIN QUERY PLAN #{Page.sanitize_sql([ Access::HIDDEN_IDS, { member_id: members(:editor).id, levels: Share::LEVELS } ])}"
    plan = ActiveRecord::Base.connection.select_rows(sql).map(&:last)
    puts plan if ENV["SHOW_PLAN"]

    assert plan.any? { it.include?("index_pages_restricted") }, plan.join("\n")
    assert plan.any? { it.include?("index_pages_on_parent_id_and_position") }, plan.join("\n")
    assert plan.none? { it.match?(/\ASCAN pages(?! USING INDEX index_pages_restricted)/) }, plan.join("\n")
  end

  private
    def restrict(page_id, editor:)
      Page.where(id: page_id).update_all(restricted: true)
      Share.create!(page_id: page_id, member: members(:editor), level: "edit", created_by: members(:owner)) if editor
    end

    def queries
      count = 0
      counter = ->(_name, _start, _finish, _id, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end
end

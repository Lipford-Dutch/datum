require "test_helper"

# A table of 10,000 rows of 30 fields: rows filter and sort quickly, and the
# lists that walk the tree (live pages, home, the sidebar, the trash) stay
# quick and never list rows. Trashing the table touches no row.
class RowsScaleTest < ActionDispatch::IntegrationTest
  ROWS = 10_000
  BOUND = 1.0 # seconds of this process's processor time (M15: not the wall clock, which a busy machine stretches); filter and sort take about 30 ms here

  setup do
    owner = members(:owner)
    @table = Page.add_table(created_by: owner, title: "Big")
    shape = Fields::Shape.new(owner, @table)
    kinds = [ [ "text", {} ] ] * 9 + [ [ "number", {} ] ] * 8 + [ [ "date", {} ] ] * 4 +
      [ [ "single_select", { choices: %w[Open Waiting Done] } ] ] * 4 + [ [ "checkbox", {} ] ] * 2 +
      [ [ "multi_select", { choices: %w[Red Green Blue] } ] ] * 2
    kinds.each_with_index { |(type, options), index| shape.add(name: "#{type} #{index}", type: type, options: options) }
    @fields = @table.fields.reload.to_a
    assert_equal 30, @fields.size

    now = Time.current
    rows = ROWS.times.map do |i|
      vals = @fields.to_h { |field| [ field.key, sample(field, i) ] }
      { parent_id: @table.id, kind: "row", title: vals[@fields.first.key], position: i, vals: JSON.generate(vals),
        created_by_id: owner.id, created_at: now, updated_at: now + 1.minute + i.seconds }
    end
    rows.each_slice(2_000) { Page.insert_all(it) }
    @number = @fields.find { it.type == "number" }
    @text = @fields.find { it.type == "text" && !it.primary? }
    @select = @fields.find { it.type == "single_select" }
    @date = @fields.find { it.type == "date" }
  end

  test "filtering and sorting 10,000 rows of 30 fields is quick" do
    open = @select.value_type.choices.first["id"]
    cases = {
      "number filter, text sort" => { filters: [ { field: @number.key, op: ">", value: 500 } ], sorts: [ { field: @text.key } ] },
      "select filter, date sort" => { filters: [ { field: @select.key, op: "is", value: open } ], sorts: [ { field: @date.key, direction: "desc" } ] },
      "text filter, number sort, far in" => { filters: [ { field: @text.key, op: "contains", value: "7" } ], sorts: [ { field: @number.key } ], offset: 2_000 }
    }
    cases.each do |name, options|
      result = nil
      elapsed = seconds { result = Page.uncached { Rows::Query.new(@table, member: members(:viewer), limit: 100, **options).result } }

      assert_operator result.total, :>, 0, name
      assert_operator elapsed, :<, BOUND, "#{name} took #{(elapsed * 1000).round} ms"
      puts "#{name}: #{(elapsed * 1000).round} ms, #{result.total} rows" if ENV["SHOW_TIMES"]
    end

    sorted = Rows::Query.new(@table, member: members(:viewer), sorts: [ { field: @number.key } ], limit: 500).result.rows
    numbers = sorted.map { it.values[@number.key] }
    assert_equal numbers.sort, numbers
  end

  test "the live pages, home and the sidebar stay quick and never list rows" do
    sign_in_as members(:viewer)
    elapsed = {}
    elapsed[:live] = seconds { assert_equal Page.not_rows.count - 1, Page.uncached { Page.live.count } } # all but Old notes
    elapsed[:home] = seconds { get root_path }
    assert_select "main li.list__item", 5, "the four live fixture pages and Big; the rows were edited later than all of them"
    assert_no_match "Row 1", response.body
    elapsed[:sidebar] = seconds { get root_page_children_path }
    assert_select ".tree__node", 3
    elapsed[:table_branch] = seconds { get page_children_path(@table) }
    assert_select ".tree__node", 0

    elapsed.each do |name, time|
      assert_operator time, :<, BOUND, "#{name} took #{(time * 1000).round} ms"
      puts "#{name}: #{(time * 1000).round} ms" if ENV["SHOW_TIMES"]
    end
  end

  test "the tree's queries use their indexes at this size" do
    plan = ->(relation) { Page.connection.select_rows("EXPLAIN QUERY PLAN #{relation.to_sql}").map(&:last).join(" | ") }

    branch = plan.(Access.new(members(:viewer)).children_of(@table))
    assert_match(/USING (COVERING )?INDEX/, branch)
    refute_match(/SCAN pages\b(?! USING)/, branch)
    rows = plan.(@table.live_rows.ordered.limit(100))
    assert_match(/USING (COVERING )?INDEX index_pages_on_parent_id_and_position/, rows)
  end

  test "trashing the table touches no row, and the trash lists only the table" do
    before = @table.live_rows.maximum(:updated_at)
    updated = 0
    counter = ->(*, payload) { updated += 1 if payload[:sql].start_with?("UPDATE") }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { @table.trash }

    assert_equal 1, updated
    assert_equal before, Page.rows.where(parent_id: @table.id).maximum(:updated_at)
    assert_equal 0, Page.live.where(id: @table.id).count

    sign_in_as members(:editor)
    elapsed = seconds { get trash_path }
    assert_response :success
    assert_select "li.list__item", 2 # Big and the fixture Old notes
    assert_operator elapsed, :<, BOUND
  end

  test "deleting the table for good takes its rows in one request" do
    @table.trash
    elapsed = seconds { @table.reload.destroy_for_good }

    assert_equal 0, Page.where(parent_id: @table.id).count
    refute Page.exists?(@table.id)
    assert_operator elapsed, :<, BOUND * 5
  end

  private
    def sample(field, i)
      case field.type
      when "text" then field.primary? ? "Row #{i}" : "Text #{(i * 7919) % 1000}"
      when "number" then (i * 31) % 1000
      when "date" then (Date.new(2026, 1, 1) + (i % 365)).iso8601
      when "single_select" then field.value_type.choices[i % 3]["id"]
      when "checkbox" then (true if i.even?)
      when "multi_select" then [ field.value_type.choices[i % 3]["id"] ]
      end
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end
end

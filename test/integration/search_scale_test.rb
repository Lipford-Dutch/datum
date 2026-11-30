require "test_helper"

# Search stays quick at 100,000 rows across tables, with what the member may
# see decided in the query. The rows are inserted directly (and indexed) to
# keep the setup short; what is measured is the search.
class SearchScaleTest < ActiveSupport::TestCase
  ROWS = 100_000
  TABLES = 10
  BOUND = 2.0 # seconds of this process's processor time (M15: not the wall clock, which a busy machine stretches)

  setup do
    owner = members(:owner)
    words = %w[roof fence gate deck porch shed patio stairs window door]
    now = Time.current
    @tables = TABLES.times.map { |t| Page.add_table(created_by: owner, title: "Table #{t}") }
    Sharing.new(owner, @tables.last).restrict
    @tables.each_with_index do |table, t|
      key = table.fields.first.key
      (ROWS / TABLES).times.each_slice(2_000) do |slice|
        Page.insert_all(slice.map do |i|
          title = "#{words[i % words.size]} job #{t}-#{i}#{" granite" if i % 1_000 == 0}"
          { parent_id: table.id, kind: "row", title: title, position: i, vals: JSON.generate(key => title), created_by_id: owner.id, created_at: now, updated_at: now }
        end)
      end
      Page.rows.where(parent_id: table.id).in_batches(of: 2_000) { |batch| Search::Index.write(batch.pluck(:id, :title).map { [ *it, "" ] }) }
    end
  end

  test "a common word, a rare word and a prefix, as an editor who cannot see one table, are quick and counted right" do
    search = Search.new(members(:editor))
    { "roof" => 9_000, "granite" => 90, "gra" => 90, "job 3-12" => 111 }.each do |text, total|
      result = nil
      elapsed = seconds { result = Page.uncached { search.find(text) } }
      assert_equal total, result.rows.total, text
      assert_equal [ Search::PER_GROUP, total ].min, result.rows.items.size, text
      assert result.rows.items.none? { it.table == @tables.last }, "nothing from the restricted table"
      assert_operator elapsed, :<, BOUND, "#{text} took #{(elapsed * 1000).round} ms"
      puts "#{text}: #{(elapsed * 1000).round} ms, #{total} rows" if ENV["SHOW_TIMES"]
    end
    assert_equal 10_000, Search.new(members(:owner)).find("roof").rows.total, "the owner counts the restricted table too"
  end

  private
    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end
end

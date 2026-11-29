require "test_helper"

# Rows::Write (with its parts in rows/write/) is the one write path for rows:
# no other file assigns vals, in Ruby or in SQL. Reading vals anywhere is fine.
class OneWritePathTest < ActiveSupport::TestCase
  WRITE_PATH = [ "app/models/rows/write.rb", *Dir.glob("app/models/rows/write/*.rb") ].freeze
  SEARCHED = %w[ app lib config db/seeds.rb bin ].freeze

  # Ways of writing vals: an assignment, a hash or keyword key, a column
  # named to an update or insert, or SQL that sets it.
  WRITES = [
    /(?<!def )\bvals\s*(\|\||&&|\+)?=(?!=|~)/,   # vals = ..., vals ||= ... (Page::Row's refusing writer aside)
    /\bvals:\s/,                                 # update(vals: ...), insert_all([{ vals: ... }])
    /["':]vals["']?\s*=>/,                       # "vals" => ..., :vals => ...
    /(write_attribute|update_column|update_columns|update_attribute|\[)\s*\(?\s*[:"']vals/, # update_column(:vals, ...), [:vals] = ...
    /\bSET\b[^;]*\bvals\s*=/i,                   # UPDATE pages SET vals = ...
    /INSERT\s+INTO\s+pages\b/i                   # a raw insert of pages
  ].freeze

  test "no file outside the write path assigns vals" do
    offenders = files.flat_map do |path|
      File.readlines(path).each_with_index.filter_map do |line, index|
        next if line.strip.start_with?("#")

        "#{path}:#{index + 1}: #{line.strip}" if WRITES.any? { line.match?(it) }
      end
    end
    assert_empty offenders
  end

  test "the check finds a write when there is one" do
    samples = [ "row.vals = {}", "Page.where(id: 1).update_all(vals: nil)", "page.update_column(:vals, '{}')",
                "execute('UPDATE pages SET title = 1, vals = json_set(vals)')", "attrs = { \"vals\" => 1 }", "self[:vals] = x" ]
    samples.each { |sample| assert WRITES.any? { sample.match?(it) }, sample }
    [ "row.values[key]", "vals.present? ? JSON.parse(vals) : {}", "Page.where(id: row.id).pick(:vals)", "if vals == other" ].each do |sample|
      refute WRITES.any? { sample.match?(it) }, sample
    end
  end

  test "a row has no writer for vals" do
    row = create_jobs_table.roof
    assert_raises(NoMethodError) { row.vals = "{}" }
  end

  private
    def files
      SEARCHED.flat_map { File.file?(it) ? [ it ] : Dir.glob("#{it}/**/*.{rb,erb,rake}") }
        .map { it.delete_prefix("#{Rails.root}/") } - WRITE_PATH
    end
end

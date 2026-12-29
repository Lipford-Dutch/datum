require "test_helper"

# The grid's cells and editors are listed in their index files. The hooks for
# adding more from outside had no caller and were removed.
class GridRegistriesTest < ActiveSupport::TestCase
  test "the removed registration hooks do not come back" do
    sources = Rails.root.glob("app/javascript/grid/{cells,editors}/index.js").map(&:read).join
    assert_no_match(/\bregister(Cell|Editor)\b/, sources)
  end
end

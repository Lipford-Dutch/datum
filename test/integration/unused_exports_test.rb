require "test_helper"

# A JavaScript export named only where it is defined is dead.
class UnusedExportsTest < ActiveSupport::TestCase
  test "every named export is used somewhere" do
    sources = Rails.root.glob("app/javascript/**/*.js").map(&:read).join("\n")
    exports = sources.scan(/^export (?:async )?(?:function|class|const|let) (\w+)/).flatten
    assert_operator exports.size, :>, 50
    assert_empty exports.select { sources.scan(/\b#{it}\b/).one? }
  end
end

require "test_helper"

# A build is never older than the newest release in CHANGELOG.md: a backup
# records the version that made it, and Datum::Restore refuses one made by a
# newer datum, so a build still at 0.2.0 after 0.2.1 shipped could not
# restore a 0.2.1 workspace (found before 0.3.0).
class VersionTest < ActiveSupport::TestCase
  test "Datum::VERSION is at least the newest version heading in CHANGELOG.md" do
    released = Rails.root.join("CHANGELOG.md").read.scan(/^## (\d+\.\d+\.\d+)\b/).flatten.map { Gem::Version.new(it) }
    assert released.any?, "CHANGELOG.md has version headings"
    newest = released.max
    assert_operator Gem::Version.new(Datum::VERSION), :>=, newest,
      "lib/datum/version.rb says #{Datum::VERSION}, but CHANGELOG.md has #{newest}: bump the version in the release commit"
  end
end

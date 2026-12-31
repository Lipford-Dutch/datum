require "test_helper"
require "open3"

# CI's two jobs for Linux, and for the Mac, each run half of the system tests (scripts/accept.sh,
# SYSTEM_HALF): together they run every file, and none twice. The function is
# taken from the script as it stands and run in bash.
class AcceptHalvesTest < ActiveSupport::TestCase
  FUNCTION = Rails.root.join("scripts/accept.sh").read[/^system_tests\(\) \{\n.*?^\}\n/m]

  test "the two halves hold every system test file once" do
    first, second = %w[1 2].map { |half| Open3.capture2("bash", "-c", "#{FUNCTION}\nsystem_tests \"$1\"", "bash", half, chdir: Rails.root.to_s).first.split }
    files = Rails.root.glob("test/system/**/*_test.rb").map { it.relative_path_from(Rails.root).to_s }.sort

    assert_equal files, (first + second).sort
    assert_in_delta first.size, second.size, 1
  end
end

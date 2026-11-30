require "test_helper"
require "open3"

# M15: scripts/accept.sh runs the system tests under with_limit, so a hung
# browser or test worker (PR #34's ran 37 minutes) fails the run with a
# sentence instead of stalling it. The function is taken from the script as
# it stands and run in bash.
class AcceptTimeLimitTest < ActiveSupport::TestCase
  FUNCTION = Rails.root.join("scripts/accept.sh").read[/^with_limit\(\) \{\n.*?^\}\n/m]

  test "a command past its limit is stopped, with whatever it started, and the step fails with a sentence" do
    marker = "3#{rand(1000..9999)}.#{rand(1000..9999)}" # an unusual number of seconds, to find the sleeps by
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    out, err, status = Open3.capture3("bash", "-c", "#{FUNCTION}\nwith_limit 1 sh -c 'sleep #{marker} & exec sleep #{marker}'")
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal 124, status.exitstatus, out
    assert_match(/ran past 1 seconds and was stopped\./, err)
    assert_operator took, :<, 20, "stopped at the limit, not when the command ended"
    assert_empty `pgrep -f "sleep #{marker}"`.strip, "nothing it started is left running"
  end

  test "a command within its limit passes its own exit status through" do
    assert_equal 0, Open3.capture3("bash", "-c", "#{FUNCTION}\nwith_limit 5 true").last.exitstatus
    assert_equal 3, Open3.capture3("bash", "-c", "#{FUNCTION}\nwith_limit 5 sh -c 'exit 3'").last.exitstatus
  end
end

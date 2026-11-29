require "test_helper"
require "open3"

class BinDatumTest < ActiveSupport::TestCase
  # A Gemfile that does not exist: anything that tried to boot Rails or
  # Bundler would fail, so passing proves version and help stay plain Ruby.
  NO_RAILS = { "BUNDLE_GEMFILE" => "/nonexistent/Gemfile" }

  test "version prints the version" do
    out, err, status = datum("version")
    assert_equal "datum #{Datum::VERSION}\n", out
    assert_empty err
    assert_equal 0, status.exitstatus
  end

  test "no arguments and help print usage and exit 0" do
    [ [], [ "help" ] ].each do |args|
      out, err, status = datum(*args)
      assert_match(/Usage: bin\/datum <command>/, out)
      assert_empty err
      assert_equal 0, status.exitstatus
    end
  end

  test "an unknown command prints usage to stderr and exits 2" do
    out, err, status = datum("nonsense")
    assert_empty out
    assert_match(/unknown command "nonsense"/, err)
    assert_match(/Usage: bin\/datum <command>/, err)
    assert_equal 2, status.exitstatus
  end

  private
    def datum(*args)
      Bundler.with_unbundled_env do
        Open3.capture3(NO_RAILS, RbConfig.ruby, Rails.root.join("bin/datum").to_s, *args)
      end
    end
end

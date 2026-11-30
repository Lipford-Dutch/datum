require "test_helper"
require "open3"

# A DATUM_TIME_ZONE that is not a time zone stops the app at boot with a
# sentence naming the variable and its value, instead of giving a new
# workspace no zone (M15: it is the zone a new workspace starts with).
class TimeZoneBootTest < ActiveSupport::TestCase
  test "the app refuses to start with an invalid DATUM_TIME_ZONE, and starts with a valid one" do
    out, err, status = boot("Mars/Olympus_Mons")
    assert_not status.success?, out
    assert_match 'datum cannot start: DATUM_TIME_ZONE is "Mars/Olympus_Mons", which is not a time zone.', err

    out, err, status = boot("America/New_York")
    assert status.success?, err
    assert_equal "America/New_York", out.strip
  end

  private
    def boot(zone)
      Dir.mktmpdir do |data|
        env = { "DATUM_TIME_ZONE" => zone, "RAILS_ENV" => "test", "DATUM_DATA" => data }
        Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", "puts Datum.default_time_zone.tzinfo.name", chdir: Rails.root.to_s)
      end
    end
end

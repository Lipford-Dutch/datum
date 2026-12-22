require "test_helper"
require "puma"
require "puma/configuration"
require_relative "../../../lib/datum/queue_mode"

# Solid Queue inside Puma forks its supervisor, which Ruby on Windows cannot
# do: there the desktop app's server stopped right after it booted.
class QueueModeTest < ActiveSupport::TestCase
  test "fork where Ruby can fork, threads in the server where it cannot" do
    assert_equal :fork, Datum.solid_queue_mode(can_fork: true)
    assert_equal :async, Datum.solid_queue_mode(can_fork: false)
  end

  test "asks this Ruby whether it can fork" do
    assert_equal Process.respond_to?(:fork) ? :fork : :async, Datum.solid_queue_mode
  end

  test "config/puma.rb runs Solid Queue in the mode this Ruby can, and only when asked to" do
    assert_equal Datum.solid_queue_mode, puma_options("SOLID_QUEUE_IN_PUMA" => "1")[:solid_queue_mode]
    with_mode(:async) { assert_equal :async, puma_options("SOLID_QUEUE_IN_PUMA" => "1")[:solid_queue_mode] }
    assert_nil puma_options({})[:solid_queue_mode]
  end

  private
    # The options config/puma.rb gives Puma, read without booting it.
    def puma_options(env)
      saved = ENV.to_h
      ENV.update(env)
      ENV.delete("SOLID_QUEUE_IN_PUMA") unless env.key?("SOLID_QUEUE_IN_PUMA")
      config = Puma::Configuration.new({}, { config_files: [ Rails.root.join("config/puma.rb").to_s ] }, ENV.to_h)
      config.clamp
      config.options
    ensure
      ENV.replace(saved)
    end

    def with_mode(mode)
      original = Datum.method(:solid_queue_mode)
      Datum.define_singleton_method(:solid_queue_mode) { |**| mode }
      yield
    ensure
      Datum.define_singleton_method(:solid_queue_mode, original)
    end
end

require "test_helper"
require "open3"

# lib/formula is a plain Ruby library loaded once with require, never managed
# by Zeitwerk, so a development reload leaves Formula and its constants intact.
class DevelopmentReloadTest < ActiveSupport::TestCase
  test "reloading in development keeps Formula and Formula::Functions intact" do
    Dir.mktmpdir do |data|
      env = { "RAILS_ENV" => "development", "DATUM_DATA" => data }
      script = "Formula.functions; Rails.application.reloader.reload!; puts Formula.functions.size"
      out, err, status = Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", script, chdir: Rails.root.to_s)
      assert status.success?, err.presence || out
      assert_operator out.strip.to_i, :>, 0
    end
  end
end

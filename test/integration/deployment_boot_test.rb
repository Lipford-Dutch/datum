require "test_helper"
require "open3"

# Invalid DATUM_TRUSTED_PROXIES or DATUM_URL stops the app at boot with a
# sentence (never a Ruby traceback), and bin/datum member add answers a
# sentence when the data folder is read-only.
class DeploymentBootTest < ActiveSupport::TestCase
  test "invalid DATUM_TRUSTED_PROXIES aborts with a sentence and no traceback" do
    Dir.mktmpdir do |data|
      env = { "DATUM_TRUSTED_PROXIES" => "garbage", "RAILS_ENV" => "test", "DATUM_DATA" => data }
      _out, err, status = Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", "puts :ok", chdir: Rails.root.to_s)
      assert_not status.success?
      assert_match(/datum cannot start: DATUM_TRUSTED_PROXIES names "garbage"/, err)
      assert_no_match(/\.rb:\d+:in /, err, "should not print a Ruby traceback")
    end
  end

  test "invalid DATUM_URL in production aborts with a sentence and no traceback" do
    Dir.mktmpdir do |data|
      env = { "DATUM_URL" => "notaurl", "RAILS_ENV" => "production", "SECRET_KEY_BASE" => "test-secret", "DATUM_DATA" => data }
      _out, err, status = Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", "puts :ok", chdir: Rails.root.to_s)
      assert_not status.success?
      assert_match(/datum cannot start: DATUM_URL is "notaurl"/, err)
      assert_no_match(/\.rb:\d+:in /, err, "should not print a Ruby traceback")
    end
  end

  test "bin/datum member add on a read-only data folder prints a sentence and no traceback" do
    Dir.mktmpdir do |data|
      env = { "RAILS_ENV" => "development", "DATUM_DATA" => data, "SCHEMA" => File.join(data, "schema.rb") }
      _, err, status = Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "db:prepare", chdir: Rails.root.to_s)
      assert status.success?, err

      FileUtils.chmod_R("a-w", data)
      begin
        _out, err, status = Open3.capture3(
          env, RbConfig.ruby, Rails.root.join("bin/datum").to_s,
          "member", "add", "--name", "Sam", "--email", "sam@example.com", "--role", "editor",
          stdin_data: "a-long-scratch-password\n", chdir: Rails.root.to_s
        )
        assert_equal 1, status.exitstatus
        assert_match(/datum: .*read-only/i, err)
        assert_no_match(/\.rb:\d+:in /, err, "should not print a Ruby traceback")
      ensure
        FileUtils.chmod_R("u+w", data)
      end
    end
  end
end

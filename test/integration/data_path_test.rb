require "test_helper"
require "open3"

# DATUM_DATA names the one folder for every database and stored file.
class DataPathTest < ActiveSupport::TestCase
  PROBE = <<~RUBY
    puts ActiveRecord::Base.connection_db_config.database
    puts ActiveStorage::Blob.service.root
    ActiveRecord::Base.configurations.configs_for(env_name: "production").each { puts it.database }
  RUBY

  test "with DATUM_DATA set, the databases and stored files resolve under it" do
    Dir.mktmpdir do |dir|
      paths = boot_and_print({ "DATUM_DATA" => dir })

      assert_equal File.join(dir, "test.sqlite3"), paths.first
      assert_equal File.join(dir, "test_files"), paths.second
      assert_equal 4, paths.drop(2).size, "production has primary, cache, queue and cable"
      paths.each { assert it.start_with?("#{dir}/"), "#{it} is outside DATUM_DATA" }
    end
  end

  test "with DATUM_DATA unset, test uses the app's own storage folder" do
    paths = boot_and_print({ "DATUM_DATA" => nil })

    assert_equal Rails.root.join("storage/test.sqlite3").to_s, paths.first
    assert_equal Rails.root.join("storage/test_files").to_s, paths.second
  end

  private
    def boot_and_print(env)
      out, err, status = Open3.capture3(env.merge("RAILS_ENV" => "test"), "bin/rails", "runner", PROBE, chdir: Rails.root)
      assert status.success?, err
      out.lines.map(&:strip).reject(&:empty?)
    end
end

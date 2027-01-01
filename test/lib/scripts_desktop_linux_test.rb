require "test_helper"
require "open3"

class ScriptsDesktopLinuxTest < ActiveSupport::TestCase
  test "each system starts both packages with and without recommended packages" do
    Dir.mktmpdir do |dir|
      packages = %w[Datum.deb Datum.AppImage].map { File.join(dir, it) }
      FileUtils.touch packages
      docker = File.join(dir, "docker")
      File.write(docker, "#!/bin/sh\necho \"$@\"\n")
      File.chmod(0o755, docker)

      env = { "PATH" => "#{dir}:#{ENV["PATH"]}", "RELEASE_TAG" => "v1.2.3" }
      output, status = Open3.capture2e(env, "bash", Rails.root.join("scripts/desktop-linux.sh").to_s, *packages)
      assert status.success?, output
      runs = output.lines.grep(/^run /)
      %w[ubuntu:24.04 ubuntu:26.04 debian:13].product(packages, %w[false true]).each do |system, package, recommended|
        assert_includes output, "Starting #{package} on #{system} (recommended=#{recommended})"
        assert_equal 1, runs.count { |run|
          run.include?("#{package}:/package#{File.extname(package)}:ro ") &&
            run.end_with?("#{system} bash /scripts/desktop-package.sh #{recommended} 1.2.3\n")
        }
      end
      assert_equal 12, runs.size
    end
  end
end

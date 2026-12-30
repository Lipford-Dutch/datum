require "test_helper"
require "open3"

# The bash of macOS (3.2) ends with 0 when a script stops on a variable that
# is not set and has a trap on EXIT, so a check could stop part way and pass.
# Each script runs here as it stands up to its trap, with /bin/bash, and then
# one line more.
class ScriptsFinishTest < ActiveSupport::TestCase
  SCRIPTS = Rails.root.glob("scripts/*.sh").select { it.read.match?(/^trap .*EXIT$/) }.freeze

  test "a script that stops on a variable that is not set fails" do
    each_script_ending_with(': "$never_set"') do |name, output, status|
      assert_match(/never_set: unbound variable/, output, name)
      assert_not status.success?, "#{name} passed"
    end
  end

  test "a script that stops with a status keeps it" do
    each_script_ending_with("exit 3") { |name, output, status| assert_equal 3, status.exitstatus, "#{name}: #{output}" }
  end

  test "a script that gets to its last line passes" do
    SCRIPTS.each { assert_equal "finished=yes\n", it.readlines.last, it.basename.to_s }
    each_script_ending_with("finished=yes") { |name, output, status| assert status.success?, "#{name}: #{output}" }
  end

  private
    def each_script_ending_with(line)
      assert_not_empty SCRIPTS
      SCRIPTS.each do |script|
        Dir.mktmpdir do |dir|
          up_to_trap = script.read[/\A.*?^trap [^\n]*EXIT\n/m]
          write dir, "scripts/check.sh", "#{up_to_trap}#{line}\n"
          # What the scripts use before their trap or in it, doing nothing.
          write dir, "bin/docker", "#!/bin/sh\n"
          write dir, "resources/ruby/bin/ruby", "#!/bin/sh\necho 1\n"
          write dir, "resources/app/bin/rails", ""
          %w[tmp log storage].each { FileUtils.mkpath "#{dir}/resources/app/#{it}" }

          env = { "PATH" => "#{dir}/bin:#{ENV["PATH"]}", "TMPDIR" => dir, "RUNNER_TEMP" => nil }
          output, status = Open3.capture2e(env, "/bin/bash", "#{dir}/scripts/check.sh", *("#{dir}/resources" if script.basename.to_s.start_with?("desktop-")))
          yield script.basename.to_s, output, status
        end
      end
    end

    def write(dir, name, text)
      path = Pathname(dir).join(name)
      path.dirname.mkpath
      path.write(text)
      path.chmod(0o755)
    end
end

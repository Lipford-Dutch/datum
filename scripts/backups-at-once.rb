# Backs one data folder up from several processes at once, as
# `bin/datum backup -` does, and checks that every backup is whole. Needs only
# Ruby and the sqlite3 gem, so it also runs where the test suite does not
# (Windows, in .github/workflows/desktop.yml).
#
#   ruby scripts/backups-at-once.rb
require "digest"
require "json"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "tmpdir"
require_relative "../lib/datum/backup"

PROCESSES = 4
EACH = 20

# One process's share: backs data up EACH times and prints what went wrong.
if ARGV.first == "--worker"
  problems = Array.new(EACH) do
    out, err = StringIO.new("".b), StringIO.new
    status = Datum::Backup.new([ "-" ], data: ARGV[1], stdout: out, stderr: err).run
    next err.string unless status.zero?

    files = {}
    Gem::Package::TarReader.new(StringIO.new(out.string)).each { files[it.full_name] = it.read if it.file? }
    named = JSON.parse(files.fetch("manifest.json")).fetch("files").to_h { [ it["path"], it["sha256"] ] }
    "not whole: #{files.keys}" unless named.keys == [ "production.sqlite3" ] && named.all? { |name, sum| Digest::SHA256.hexdigest(files.fetch(name)) == sum }
  rescue StandardError => error
    error.full_message(highlight: false)
  end.compact
  puts problems.first(3)
  exit problems.empty?
end

Dir.mktmpdir do |data|
  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  database.execute("CREATE TABLE rows (title TEXT)")
  database.close
  File.write(File.join(data, Datum::Restore::Swap::MARK), "from a restore") # hidden, and never in a backup

  workers = Array.new(PROCESSES) { spawn(RbConfig.ruby, __FILE__, "--worker", data) }
  failed = workers.count { !Process.wait2(it).last.success? }
  left = Dir.children(data) - [ "production.sqlite3", Datum::Restore::Swap::MARK ]
  abort "#{failed} of #{PROCESSES} processes had a backup fail; left behind: #{left}" if failed.positive? || left.any?
end
puts "#{PROCESSES * EACH} backups made at the same time, all whole."

# Backs a data folder up, restores it over itself, and checks that what a
# restore flushes to the disk can be flushed here. Needs only Ruby and the
# sqlite3 gem, so it also runs where the test suite does not (Windows, in
# .github/workflows/desktop.yml). With --time it says how long a restore of
# 2,000 files takes with each kind of flush instead (a Mac, in ci.yml).
#
#   ruby scripts/restore-flushes.rb [--time]
require "stringio"
require "tmpdir"
require_relative "../lib/datum/restore"

SWAP = Datum::Restore::Swap

# Makes a data folder of so many files of size bytes, and a backup of it.
def prepare(scratch, files, size)
  data, backup = File.join(scratch, "data"), File.join(scratch, "backup")
  bytes = Random.new(1).bytes(size)
  files.times do |number|
    folder = File.join(data, "files", format("%02x", number % 256))
    FileUtils.mkdir_p(folder)
    File.binwrite(File.join(folder, number.to_s), bytes)
  end
  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  database.execute("CREATE TABLE rows (title TEXT)")
  database.execute("INSERT INTO rows VALUES ('Roof')")
  database.close
  out = StringIO.new
  Datum::Backup.new([ backup ], data: data, stdout: out, stderr: out).run.zero? or abort out.string
  [ data, backup ]
end

def restore(data, backup)
  out = StringIO.new
  Datum::Restore.new([ backup, "--replace" ], data: data, stdout: out, stderr: out, environment: "production", migrate: -> { true }).run.zero? or abort out.string
end

if ARGV.first == "--time"
  Dir.mktmpdir do |scratch|
    data, backup = prepare(scratch, 2_000, 600_000)
    kinds = { "as datum does it" => SWAP.method(:sync), "with plain fsync" => :fsync.to_proc, "with no flush" => ->(_file) { } }
    kinds.each do |kind, sync|
      SWAP.define_singleton_method(:sync) { |file| sync.call(file) }
      times = Array.new(3) do
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        restore(data, backup)
        (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(1)
      end
      puts "2,000 files, 1.2 GB, #{kind}: #{times.sort[1]} s (of #{times.join(", ")})"
    end
  end
  exit
end

flushed = Hash.new(0)
sync, flush = SWAP.method(:sync), SWAP.method(:flush)
SWAP.define_singleton_method(:sync) do |file|
  sync.call(file).tap { flushed[File.directory?(file.path) ? "folders" : "files"] += 1 }
end
SWAP.define_singleton_method(:flush) do |path|
  before = flushed.values.sum
  flush.call(path)
  next if flushed.values.sum > before

  abort "#{path} was not flushed" unless File.directory?(path)
  flushed["folders skipped"] += 1
end

Dir.mktmpdir do |scratch|
  data, backup = prepare(scratch, 1, 6)
  file = Dir.glob(File.join(data, "files/*/*")).first
  stored = File.binread(file)
  File.binwrite(file, "changed since")
  restore(data, backup)

  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  title = database.get_first_value("SELECT title FROM rows")
  database.close
  abort "not restored" unless title == "Roof" && File.binread(file) == stored
  abort "left behind: #{Dir.children(data)}" if Dir.exist?(File.join(data, "restore-staging"))
end
puts "Restored. Flushed: #{flushed.map { |what, count| "#{count} #{what}" }.join(", ")}."

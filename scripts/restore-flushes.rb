# Backs a data folder up, restores it over itself, and checks that what a
# restore flushes to the disk can be flushed here, a read-only file too. Needs
# only Ruby and the sqlite3 gem, so it also runs where the test suite does not
# (Windows, in .github/workflows/desktop.yml).
#
#   ruby scripts/restore-flushes.rb
require "stringio"
require "tmpdir"
require_relative "../lib/datum/restore"

SWAP = Datum::Restore::Swap

# Makes a data folder with a stored file, and a backup of it with that file read-only.
def prepare(scratch)
  data, backup = File.join(scratch, "data"), File.join(scratch, "backup")
  FileUtils.mkdir_p(File.join(data, "files/ab"))
  file = File.join(data, "files/ab/abcd")
  File.binwrite(file, "a file")
  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  database.execute("CREATE TABLE rows (title TEXT)")
  database.execute("INSERT INTO rows VALUES ('Roof')")
  database.close
  out = StringIO.new
  Datum::Backup.new([ backup ], data: data, stdout: out, stderr: out).run.zero? or abort out.string
  File.chmod(0o400, File.join(backup, "files/ab/abcd"))
  [ data, backup, file ]
end

def restore(data, backup)
  out = StringIO.new
  Datum::Restore.new([ backup, "--replace" ], data: data, stdout: out, stderr: out, environment: "production", migrate: -> { true }).run.zero? or abort out.string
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
  data, backup, file = prepare(scratch)
  File.binwrite(file, "changed since")
  File.chmod(0o400, file) # the old one, deleted after
  restore(data, backup)

  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  title = database.get_first_value("SELECT title FROM rows")
  database.close
  abort "not restored" unless title == "Roof" && File.binread(file) == "a file"
  abort "the file is no longer read-only" if File.writable?(file)
  abort "left behind: #{Dir.children(data)}" if Dir.exist?(File.join(data, "restore-staging"))
end
puts "Restored. Flushed: #{flushed.map { |what, count| "#{count} #{what}" }.join(", ")}."

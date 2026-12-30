# Starts several restores into one data folder at the same moment, over and
# over, and checks that the data is always one backup's, whole. Then it kills a
# restore while it runs and checks that the next one is not kept out. Needs
# only Ruby and the sqlite3 gem, like backups-at-once.rb beside it.
#
#   ruby scripts/restores-at-once.rb
require "fileutils"
require "rbconfig"
require "stringio"
require "tmpdir"
require_relative "../lib/datum/backup"
require_relative "../lib/datum/restore"

PROCESSES = 4
ROUNDS = 10
FILES = 8
RUNNING = "another restore is running".freeze

def restore(backup, data, pause: nil)
  err = StringIO.new
  migrate = -> { (puts "in place"; $stdout.flush; sleep pause) if pause; true }
  status = Datum::Restore.new([ backup, "--replace" ], data: data, stdout: StringIO.new, stderr: err, environment: "production", migrate: migrate).run
  [ status, err.string ]
end

# One process: loads all it needs, waits for the word, then restores.
if ARGV.first == "--worker"
  puts "ready"
  $stdout.flush
  $stdin.gets
  status, err = restore(ARGV[1], ARGV[2], pause: ARGV[3]&.to_f)
  puts err
  exit status
end

def worker(*arguments) = IO.popen([ RbConfig.ruby, __FILE__, "--worker", *arguments ], "r+").tap(&:gets)

# Which backup each thing in the data folder is from.
def whose(data)
  database = SQLite3::Database.new(File.join(data, "production.sqlite3"))
  [ database.get_first_value("SELECT name FROM whose") ] + Array.new(FILES) { File.read(File.join(data, "files", it.to_s)) }
rescue SystemCallError, SQLite3::Exception => error
  [ error.message ]
ensure
  database&.close
end

Dir.mktmpdir do |root|
  data = File.join(root, "data")
  backups = Array.new(PROCESSES) do |number|
    source = File.join(root, "source-#{number}")
    FileUtils.mkdir_p(File.join(source, "files"))
    database = SQLite3::Database.new(File.join(source, "production.sqlite3"))
    database.execute("CREATE TABLE whose (name TEXT)")
    database.execute("INSERT INTO whose VALUES (?)", [ number.to_s ])
    database.close
    FILES.times { File.write(File.join(source, "files", it.to_s), number.to_s) }
    File.join(root, "backup-#{number}").tap do |backup|
      Datum::Backup.new([ backup ], data: source, stdout: StringIO.new).run.zero? or abort "a backup failed"
    end
  end
  FileUtils.mkdir_p(data)

  ROUNDS.times do |round|
    workers = backups.map { worker(it, data) }
    workers.each(&:puts)
    said = workers.map { |process| [ process.read, process.close, $?.success? ] }
    restored = said.each_index.select { said[it].last }.map(&:to_s)
    refused = said.reject(&:last).map(&:first)
    found = whose(data).uniq
    next if found.size == 1 && restored.include?(found.first) && refused.all? { it.include?(RUNNING) }

    abort "round #{round + 1}: the data is from #{found}, and the restores that said they worked are #{restored}; the others said: #{refused}"
  end

  running = worker(backups.first, data, "60")
  running.puts
  running.gets # it is in place, and still running
  _, refusal = restore(backups.last, data)
  abort "a second restore was let in: #{refusal}" unless refusal.include?(RUNNING)
  Process.kill(:KILL, running.pid)
  running.close
  status, err = restore(backups.last, data)
  abort "a restore was kept out by one that was killed: #{err}" unless status.zero?
end
puts "#{ROUNDS} times #{PROCESSES} restores at the same time: the data was always one backup's, whole."

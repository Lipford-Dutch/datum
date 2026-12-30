require "test_helper"
require "open3"
require_relative "../../lib/datum/backup"
require_relative "../../lib/datum/restore"

# M15: bin/datum backup and restore. A backup taken while a database is
# being written holds every row that existed when it began, and its
# checksums verify; a restore refuses a damaged backup, a newer version's,
# and a folder that already holds data unless told to replace it, and runs
# the migrations on a backup from an older version.
class BackupRestoreTest < ActiveSupport::TestCase
  setup do
    @scratch = Pathname.new(Dir.mktmpdir)
    @data = @scratch.join("data")
    @data.mkpath
  end

  teardown { FileUtils.rm_rf(@scratch) }

  test "a backup taken while rows are written holds every row there at its start, and the files with checksums" do
    database = SQLite3::Database.new(@data.join("production.sqlite3").to_s)
    database.execute("PRAGMA journal_mode = WAL")
    database.execute("CREATE TABLE rows (id INTEGER PRIMARY KEY, title TEXT)")
    500.times { database.execute("INSERT INTO rows (title) VALUES (?)", [ "Row #{it}" ]) }
    @data.join("files/ab/cd").mkpath
    @data.join("files/ab/cd/abcd1234").write("a stored file")
    @data.join("secret_key_base").write("s3cret")

    writing = true
    writer = Thread.new do
      other = SQLite3::Database.new(@data.join("production.sqlite3").to_s)
      other.busy_timeout = 5_000
      while writing
        other.execute("INSERT INTO rows (title) VALUES ('Written during')")
        sleep 0.001 # lets this process's other thread, the backup, run
      end
      other.close
    end
    sleep 0.05
    at_start = database.get_first_value("SELECT count(*) FROM rows")
    status, out, err = backup(@scratch.join("backup"))
    writing = false
    writer.join

    assert_equal 0, status, err
    assert_match(/\ABacked up 1 databases and 1 files to /, out)
    copy = SQLite3::Database.new(@scratch.join("backup/production.sqlite3").to_s)
    assert_equal "ok", copy.get_first_value("PRAGMA integrity_check")
    assert_operator copy.get_first_value("SELECT count(*) FROM rows"), :>=, at_start
    assert_equal 500, copy.get_first_value("SELECT count(*) FROM rows WHERE title LIKE 'Row %'")
    manifest = JSON.parse(@scratch.join("backup/manifest.json").read)
    assert_equal Datum::VERSION, manifest["datum"]
    assert_equal %w[production.sqlite3 files/ab/cd/abcd1234 secret_key_base], manifest["files"].map { it["path"] }
    manifest["files"].each { assert_equal it["sha256"], Digest::SHA256.file(@scratch.join("backup", it["path"])).hexdigest }
    modes = @scratch.join("backup").glob("**/*").to_h { [ it.relative_path_from(@scratch.join("backup")).to_s, format("%o", it.stat.mode & 0o777) ] }
    assert_equal [ "700" ], ([ @scratch.join("backup") ] + @scratch.join("backup").glob("**/*").select(&:directory?)).map { format("%o", it.stat.mode & 0o777) }.uniq, "every folder is the owner's alone"
    assert_equal [ "600" ], modes.reject { |path, _| @scratch.join("backup", path).directory? }.values.uniq, "every file is the owner's alone: #{modes.inspect}"

    restored = @scratch.join("restored")
    status, out, err = restore(@scratch.join("backup"), data: restored)
    assert_equal 0, status, err
    assert_match(/Restored the backup made by datum #{Datum::VERSION}/, out)
    assert_equal "a stored file", restored.join("files/ab/cd/abcd1234").read
    assert_equal 500, SQLite3::Database.new(restored.join("production.sqlite3").to_s).get_first_value("SELECT count(*) FROM rows WHERE title LIKE 'Row %'")
  end

  test "a restore refuses a damaged backup, a newer version's, a folder that is not a backup, and a folder with data unless told to replace it" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (id INTEGER PRIMARY KEY)")
    backup(@scratch.join("backup"))
    assert_equal [ 1, "", "datum: #{@scratch.join("backup")} is not empty. Back up into a new or empty folder.\n" ], backup(@scratch.join("backup"))

    fresh = @scratch.join("fresh volume")
    fresh.mkpath
    fresh.join("secret_key_base").write("made by the image's first start")
    assert_equal 0, restore(@scratch.join("backup"), data: fresh).first, "a folder holding only a secret key is empty enough"

    status, _, err = restore(@scratch.join("backup"), data: @data)
    assert_equal 1, status
    assert_equal "datum: #{@data} already holds data. Restore into an empty DATUM_DATA, or add --replace to delete what is there first.\n", err
    @data.join("left over.txt").write("x")
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_not @data.join("left over.txt").exist?

    @scratch.join("backup/production.sqlite3").open("a") { it.write("tampered") }
    status, _, err = restore(@scratch.join("backup"), data: @scratch.join("empty"))
    assert_equal [ 1, "datum: production.sqlite3 does not match its checksum: the backup is damaged.\n" ], [ status, err ]
    assert_not @scratch.join("empty").exist?, "nothing is restored from a damaged backup"

    manifest = @scratch.join("backup/manifest.json")
    manifest.write(JSON.generate(JSON.parse(manifest.read).merge("datum" => "99.0.0")))
    assert_match(/made by datum 99.0.0, newer than this one/, restore(@scratch.join("backup"), data: @scratch.join("empty"))[2])
    assert_match(/holds no manifest.json: it is not a datum backup/, restore(@scratch, data: @scratch.join("empty"))[2])
  end

  test "restore pauses active webhooks and stops pending deliveries by default, unless --keep-connections is passed" do
    db = SQLite3::Database.new(@data.join("production.sqlite3").to_s)
    db.execute("CREATE TABLE webhooks (id INTEGER PRIMARY KEY, url TEXT, disabled_at TEXT, disabled_reason TEXT, updated_at TEXT)")
    db.execute("CREATE TABLE deliveries (id INTEGER PRIMARY KEY, webhook_id INTEGER, state TEXT, next_attempt_at TEXT, updated_at TEXT)")
    db.execute("INSERT INTO webhooks (id, url, disabled_at, disabled_reason, updated_at) VALUES (1, 'https://a.example/hook', NULL, NULL, '2026-12-01 00:00:00')")
    db.execute("INSERT INTO webhooks (id, url, disabled_at, disabled_reason, updated_at) VALUES (2, 'https://b.example/hook', '2026-12-01 00:00:00', 'Already off', '2026-12-01 00:00:00')")
    db.execute("INSERT INTO deliveries (id, webhook_id, state, next_attempt_at, updated_at) VALUES (10, 1, 'pending', '2026-12-02 00:00:00', '2026-12-01 00:00:00')")
    db.execute("INSERT INTO deliveries (id, webhook_id, state, next_attempt_at, updated_at) VALUES (11, 1, 'delivered', NULL, '2026-12-01 00:00:00')")
    db.close

    assert_equal 0, backup(@scratch.join("backup")).first

    paused_dir = @scratch.join("restored-paused")
    status, out, err = restore(@scratch.join("backup"), data: paused_dir)
    assert_equal 0, status, err
    assert_match(/Paused 1 active webhook/, out)

    paused_db = SQLite3::Database.new(paused_dir.join("production.sqlite3").to_s)
    active_hook = paused_db.get_first_row("SELECT disabled_at, disabled_reason FROM webhooks WHERE id = 1")
    assert_not_nil active_hook[0], "active webhook is paused on restore"
    assert_equal Datum::Restore::PAUSED_REASON, active_hook[1]
    existing_off = paused_db.get_first_row("SELECT disabled_at, disabled_reason FROM webhooks WHERE id = 2")
    assert_equal [ "2026-12-01 00:00:00", "Already off" ], existing_off, "already-disabled webhook keeps its reason"
    assert_equal [ "stopped", nil ], paused_db.get_first_row("SELECT state, next_attempt_at FROM deliveries WHERE id = 10")
    assert_equal "delivered", paused_db.get_first_value("SELECT state FROM deliveries WHERE id = 11")
    paused_db.close

    kept_dir = @scratch.join("restored-kept")
    status, out, err = restore(@scratch.join("backup"), "--keep-connections", data: kept_dir)
    assert_equal 0, status, err
    assert_no_match(/Paused/, out)

    kept_db = SQLite3::Database.new(kept_dir.join("production.sqlite3").to_s)
    assert_nil kept_db.get_first_value("SELECT disabled_at FROM webhooks WHERE id = 1"), "--keep-connections leaves active webhooks on"
    assert_equal "pending", kept_db.get_first_value("SELECT state FROM deliveries WHERE id = 10")
    kept_db.close
  end

  test "a restore whose migrations fail has paused the webhooks already, and says what to do" do
    make_webhook
    assert_equal 0, backup(@scratch.join("backup")).first
    { "false" => -> { false }, "raised" => -> { raise Errno::ENOSPC }, "killed" => -> { raise Interrupt } }.each do |how, migrate|
      err = StringIO.new
      restore = Datum::Restore.new([ @scratch.join("backup").to_s ], data: @scratch.join(how), stdout: StringIO.new, stderr: err, environment: "production", migrate: migrate)
      how == "killed" ? assert_raises(Interrupt) { restore.run } : assert_equal(1, restore.run)
      assert_equal [ Datum::Restore::PAUSED_REASON, "stopped", "stopped" ], webhook_in(how), how
      assert_match "datum: the backup is in place with its webhooks paused and its rules' webhook calls held, but its databases could not be brought up to date. " \
        "Keep datum stopped, run bin/rails db:prepare to see why, and start datum once that succeeds.\n", err.string unless how == "killed"
    end

    err = StringIO.new
    assert_equal 1, Datum::Restore.new([ @scratch.join("backup").to_s, "--keep-connections" ], data: @scratch.join("kept"), stdout: StringIO.new, stderr: err, environment: "production", migrate: -> { false }).run
    assert_equal [ nil, "pending", "sending" ], webhook_in("kept")
    assert_match "the backup is in place with its webhooks and rules as they were, but", err.string
  end

  test "a restore holds the calls of rules that call a webhook and stops their deliveries, unless --keep-connections is passed" do
    settings = JSON.generate("url" => "https://a.example/hook", "allow_private" => false)
    SQLite3::Database.new(@data.join("production.sqlite3").to_s) do |db|
      db.execute("CREATE TABLE rules (id INTEGER PRIMARY KEY, action TEXT, action_settings TEXT, enabled INTEGER, updated_at TEXT)")
      db.execute("CREATE TABLE deliveries (id INTEGER PRIMARY KEY, webhook_id INTEGER, state TEXT, next_attempt_at TEXT, updated_at TEXT)")
      db.execute("INSERT INTO rules (id, action, action_settings, enabled) VALUES (1, 'webhook', ?, 1), (2, 'webhook', ?, 0), (3, 'notify', '{\"member\":1}', 1)", [ settings, settings ])
      db.execute("INSERT INTO deliveries (id, state, next_attempt_at) VALUES (1, 'pending', '2026-12-02'), (2, 'sending', NULL), (3, 'delivered', NULL)")
    end
    assert_equal 0, backup(@scratch.join("backup")).first
    read = ->(folder) do
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        return_value = [ db.execute("SELECT action_settings, enabled FROM rules ORDER BY id").map { |text, on| [ JSON.parse(text), on ] },
          db.execute("SELECT state, next_attempt_at FROM deliveries ORDER BY id") ]
        break return_value
      end
    end

    status, out, err = restore(@scratch.join("backup"), data: @scratch.join("held"))
    assert_equal 0, status, err
    assert_match "Held the webhook calls of 2 rules: they call nothing until someone presses \"Turn calls back on\" on the rule's page", out
    rules, deliveries = read.("held")
    held = JSON.parse(settings).merge("calls_held" => true)
    assert_equal [ [ held, 1 ], [ held, 0 ], [ { "member" => 1 }, 1 ] ], rules
    assert_equal [ [ "stopped", nil ], [ "stopped", nil ], [ "delivered", nil ] ], deliveries

    status, out, err = restore(@scratch.join("backup"), "--keep-connections", data: @scratch.join("kept"))
    assert_equal 0, status, err
    assert_no_match(/Held/, out)
    rules, deliveries = read.("kept")
    assert_equal JSON.parse(settings), rules.first.first
    assert_equal [ [ "pending", "2026-12-02" ], [ "sending", nil ], [ "delivered", nil ] ], deliveries
  end

  test "a restore that cannot pause the webhooks leaves the data as it was" do
    make_webhook
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("left over.txt").write("x")
    SQLite3::Database.new(@scratch.join("backup/production.sqlite3").to_s) do |db|
      db.execute("CREATE TRIGGER stay BEFORE UPDATE ON webhooks BEGIN SELECT RAISE(ABORT, 'no'); END")
    end
    manifest = JSON.parse(@scratch.join("backup/manifest.json").read)
    manifest["files"].each { it["sha256"] = Digest::SHA256.file(@scratch.join("backup", it["path"])).hexdigest }
    @scratch.join("backup/manifest.json").write(JSON.generate(manifest))
    before = contents(@data)

    assert_failed_restore
    assert before == contents(@data), "a file changed"
  end

  # A browser's cookie and an agent's place in the events feed outlive the
  # data a restore replaces. A session is known by its own secret and the
  # backup's sessions end; the feed's ids go on from the highest known, and
  # its generation changes, for when that is not the highest given out.
  test "a restore ends every session, moves events on past the highest known id, and changes the feed's generation" do
    make_ids(sessions: 1, events: 2)
    assert_equal 0, backup(@scratch.join("backup")).first
    given_out = make_ids(sessions: 3, events: 5)["events"]
    before = generation_in("data")

    { "one" => [], "two" => [], "data" => [ "--replace" ] }.each do |folder, flags|
      status, out, err = restore(@scratch.join("backup"), *flags, data: @scratch.join(folder))
      assert_equal 0, status, err
      assert_match "Everyone is signed out", out
      assert_equal 0, ids_in(folder)["sessions"]
    end
    assert_equal 4, [ before, *%w[one two data].map { generation_in(it) } ].uniq.size, "each restore has a generation of its own"
    assert_equal [ 3, 3, given_out + 1 ], %w[one two data].map { make_ids(it, events: 1)["events"] }
  end

  test "restores of a backup made after a restore, with the clock set back, stay apart by their generation" do
    make_ids(sessions: 1, events: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    make_ids(sessions: 8, events: 8)
    assert_equal 0, backup(@scratch.join("again")).first
    travel(-1.hour)
    generations = %w[one two].map do |folder|
      assert_equal 0, restore(@scratch.join("again"), data: @scratch.join(folder)).first
      travel(3.seconds)
      assert_equal 0, ids_in(folder)["sessions"]
      generation_in(folder)
    end
    assert_equal 3, [ generation_in("data"), *generations ].uniq.size
  end

  test "a thousand restores leave the event ids as small as the events there were" do
    make_ids(events: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    seen = 1_000.times.map do
      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
      make_ids(events: 1)["events"]
    end
    assert_equal (2..1_001).to_a, seen, "each is new, and far below 2**53, past which JSON's numbers are not exact"
  end

  test "sessions end, events move on and the generation changes before the data is in place, whatever the migrations do" do
    make_ids(sessions: 1, events: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    before = generation_in("data")
    { "false" => -> { false }, "raised" => -> { raise Errno::ENOSPC }, "killed" => -> { raise Interrupt } }.each do |how, migrate|
      given_out = make_ids(sessions: 3, events: 3)["events"]
      restore = Datum::Restore.new([ @scratch.join("backup").to_s, "--replace" ], data: @data, stdout: StringIO.new, stderr: StringIO.new, environment: "production", migrate: migrate)
      how == "killed" ? assert_raises(Interrupt) { restore.run } : assert_equal(1, restore.run)
      assert_equal 0, ids_in("data")["sessions"], how
      assert_not_equal before, before = generation_in("data"), how
      assert_equal given_out + 1, make_ids(events: 1)["events"], how
    end
  end

  test "an events table the migrations make, or make anew, goes on from the highest known id too" do
    make_ids(events: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    given_out = make_ids(events: 3)["events"]
    migrate = lambda do
      SQLite3::Database.new(@data.join("production.sqlite3").to_s) do |db|
        db.execute("DROP TABLE events")
        RESTORED_TABLES.each { |sql| db.execute(sql) }
      end
      true
    end
    err = StringIO.new
    assert_equal 0, Datum::Restore.new([ @scratch.join("backup").to_s, "--replace" ], data: @data, stdout: StringIO.new, stderr: err, environment: "production", migrate: migrate).run, err.string
    assert_equal given_out + 1, make_ids(events: 1)["events"]
  end

  test "events removed for their age before the backup still count when the migrations rebuild their table" do
    make_ids(events: 12)
    SQLite3::Database.new(@data.join("production.sqlite3").to_s) { |db| db.execute("DELETE FROM events WHERE id > 2") }
    assert_equal 0, backup(@scratch.join("backup")).first
    { "none" => 0, "two" => 2 }.each do |folder, kept|
      migrate = lambda do
        SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
          db.execute("ALTER TABLE events RENAME TO old_events")
          RESTORED_TABLES.each { |sql| db.execute(sql) }
          db.execute("INSERT INTO events SELECT * FROM old_events WHERE id <= ?", [ kept ])
          db.execute("DROP TABLE old_events")
        end
        true
      end
      err = StringIO.new
      assert_equal 0, Datum::Restore.new([ @scratch.join("backup").to_s ], data: @scratch.join(folder), stdout: StringIO.new, stderr: err, environment: "production", migrate: migrate).run, err.string
      assert_equal 13, make_ids(folder, events: 1)["events"], "#{kept} kept"
    end
  end

  test "a restore replaces a database that cannot be read" do
    make_ids(sessions: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("production.sqlite3").write("not a database at all" * 100)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 0, status, err
    assert_not_equal "first", generation_in("data")
  end

  test "a backup sent as a tar archive on standard output restores from standard input; its files stay private inside it" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("INSERT INTO rows VALUES ('kept')")
    @data.join("secret_key_base").write("s3cret")
    @data.join("files/ab/cd").mkpath
    @data.join("files/ab/cd/abcd1234").write("a stored file")
    out, err = StringIO.new("".b), StringIO.new
    assert_equal 0, Datum::Backup.new([ "-" ], data: @data, stdout: out, stderr: err).run, err.string
    assert_match(/\ABacked up 1 databases and 1 files\.\n\z/, err.string, "what it says goes to standard error, not into the archive")
    archive = @scratch.join("backup.tar")
    archive.binwrite(out.string)
    listing, = Open3.capture2("tar", "-tvf", archive.to_s) # the system's tar reads it
    entries = listing.lines.to_h { [ it.split.last.delete_suffix("/"), it[0, 10] ] }
    assert_equal({ "files" => "drwx------", "files/ab" => "drwx------", "files/ab/cd" => "drwx------", "files/ab/cd/abcd1234" => "-rw-------",
      "manifest.json" => "-rw-------", "production.sqlite3" => "-rw-------", "secret_key_base" => "-rw-------" }, entries)

    restored = @scratch.join("restored")
    status, = restore_from(out.string, data: restored)
    assert_equal 0, status
    assert_equal [ "kept" ], SQLite3::Database.new(restored.join("production.sqlite3").to_s).execute("SELECT title FROM rows").flatten
    assert_equal "s3cret", restored.join("secret_key_base").read
    assert_equal "a stored file", restored.join("files/ab/cd/abcd1234").read

    damaged = out.string.dup
    damaged[damaged.size / 2, 64] = "x" * 64
    assert_equal 1, restore_from(damaged, data: @scratch.join("other")).first
    assert_equal [ 1, "datum: standard input is not a datum backup's archive.\n" ], restore_from("not a tar", data: @scratch.join("other")).values_at(0, 2)
  end

  test "the real commands: a backup from an older version restores, and its migrations run" do
    old = @scratch.join("old")
    *, previous, latest = ActiveRecord::Base.connection_pool.migration_context.migrations.map(&:version).sort
    run!({ "DATUM_DATA" => old.to_s }, "bin/rails", "db:create", "db:migrate", "VERSION=#{previous}")
    run!({ "DATUM_DATA" => old.to_s }, "bin/datum", "backup", @scratch.join("backup").to_s)
    manifest = @scratch.join("backup/manifest.json")
    manifest.write(JSON.generate(JSON.parse(manifest.read).merge("datum" => "0.0.0")))

    out = run!({ "DATUM_DATA" => @scratch.join("new").to_s }, "bin/datum", "restore", @scratch.join("backup").to_s)
    assert_match(/Restored the backup made by datum 0.0.0/, out)
    versions = SQLite3::Database.new(@scratch.join("new/development.sqlite3").to_s).execute("SELECT version FROM schema_migrations").flatten.map(&:to_i)
    assert_includes versions, latest
  end

  # SQLite's backup step answers with a result code and never raises: a
  # full disk gave the same code for ever, and the backup never ended.
  test "a backup that cannot be written stops with its reason" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    step = SQLite3::Backup.instance_method(:step)
    SQLite3::Backup.define_method(:step) { |*| SQLite3::Constants::ErrorCode::IOERR }
    err = StringIO.new
    status = Timeout.timeout(20) { Datum::Backup.new([ @scratch.join("backup").to_s ], data: @data, stdout: StringIO.new, stderr: err).run }
    assert_equal 1, status
    assert_match(/the backup could not be written: copying production.sqlite3 failed/, err.string)
  ensure
    SQLite3::Backup.define_method(:step, step) if step
  end

  test "a backup hitting a read-only data folder explains why instead of printing a raw SQLite code" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    step = SQLite3::Backup.instance_method(:step)
    SQLite3::Backup.define_method(:step) { |*| 1544 } # SQLITE_READONLY_DIRECTORY
    err = StringIO.new
    status = Datum::Backup.new([ @scratch.join("backup").to_s ], data: @data, stdout: StringIO.new, stderr: err).run
    assert_equal 1, status
    assert_match(/read-only/i, err.string)
    assert_no_match(/SQLite result 1544/, err.string)
  ensure
    SQLite3::Backup.define_method(:step, step) if step
  end

  test "an archive on standard output is staged beside the data, and nothing of it is left there" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    staged = []
    seen = -> { staged.concat(@data.join("backup-staging").glob("*/backup/*").map { it.basename.to_s }) }
    out = StringIO.new("".b)
    assert_equal 0, Datum::Backup.new([ "-" ], data: @data, stdout: out, stderr: StringIO.new, progress: seen).run
    assert_includes staged, "production.sqlite3"
    assert_not @data.join("backup-staging").exist?
    assert_equal 0, restore_from(out.string, data: @scratch.join("restored")).first, "the staging folder is not in the archive's way"
  end

  test "a backup clears stale staging folders from killed runs without touching a running backup's folder" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    staging = @data.join("backup-staging")
    stale_legacy = staging.join("datum-backup-legacy")
    stale_legacy.join("backup").mkpath
    stale_legacy.join("backup/production.sqlite3").write("stale")
    stale_killed = staging.join("datum-backup-killed")
    stale_killed.mkpath
    stale_killed.join(".lock").write("")

    ready, go = Queue.new, Queue.new
    out1 = StringIO.new("".b)
    first = Thread.new do
      Datum::Backup.new([ "-" ], data: @data, stdout: out1, stderr: StringIO.new, progress: -> {
        ready << true
        go.pop
      }).run
    end
    ready.pop

    out2 = StringIO.new("".b)
    status2 = Datum::Backup.new([ "-" ], data: @data, stdout: out2, stderr: StringIO.new).run
    assert_equal 0, status2
    assert_not stale_legacy.exist?, "stale staging folder without lock should be removed"
    assert_not stale_killed.exist?, "stale staging folder with unlocked .lock should be removed"
    assert_equal 1, staging.children.count(&:directory?), "the running backup's staging folder must stay untouched"

    go << true
    assert_equal 0, first.value
    assert_not staging.exist?, "backup-staging is removed once the last backup finishes"
  ensure
    go&.push(true)
    first&.join
  end

  test "several backups of one data folder made at the same time all succeed" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    results = @scratch.join("results")
    results.mkpath
    pids = Array.new(4) do |number|
      fork do
        said = Array.new(40) do
          err = StringIO.new
          Datum::Backup.new([ "-" ], data: @data, stdout: StringIO.new("".b), stderr: err).run.zero? ? "ok" : err.string
        rescue SystemCallError => error
          error.message
        end
        results.join(number.to_s).write(said.tally.map { |what, count| "#{count} #{what}" }.join("\n"))
        exit!(0)
      end
    end
    pids.each { Process.wait(it) }
    assert_equal [ "40 ok" ] * 4, results.children.sort.map(&:read)
    assert_not @data.join("backup-staging").exist?
  end

  test "a backup makes its folder again when Windows refuses it while the one it goes in is removed" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    windows, make, refused, tries = Gem.method(:win_platform?), Dir.method(:mktmpdir), 2, 0
    Dir.define_singleton_method(:mktmpdir) { |*args, **options, &block| (tries += 1) <= refused ? raise(Errno::EACCES) : make.call(*args, **options, &block) }
    back_up = -> { tries = 0; Datum::Backup.new([ "-" ], data: @data, stdout: StringIO.new("".b), stderr: StringIO.new).run }

    Gem.define_singleton_method(:win_platform?) { true }
    assert_equal 0, back_up.call
    assert_equal 3, tries
    refused = Float::INFINITY # a folder it may not write to
    assert_raises(Errno::EACCES, &back_up)
    assert_equal 100, tries

    Gem.define_singleton_method(:win_platform?) { false }
    assert_raises(Errno::EACCES, &back_up)
    assert_equal 1, tries
  ensure
    Dir.define_singleton_method(:mktmpdir, make)
    Gem.define_singleton_method(:win_platform?, windows)
  end

  test "restoring an archive stages under the data folder, removes staging, and refuses a backup missing this environment's database" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    out = StringIO.new("".b)
    assert_equal 0, Datum::Backup.new([ "-" ], data: @data, stdout: out, stderr: StringIO.new).run

    # Wrong environment: backup has production.sqlite3, restore expects development.sqlite3
    wrong_env = @scratch.join("wrong-env")
    status, _stdout, err = restore_from(out.string, data: wrong_env, environment: "development")
    assert_equal 1, status
    assert_match(/holds no development\.sqlite3 database for the development environment/, err)
    assert_not wrong_env.exist?, "nothing is left behind when restore refuses"

    # Staging happens inside @data/restore-staging and is cleaned up afterwards
    staged_under_data = false
    restored = @scratch.join("staged-restore")
    status = Datum::Restore.new([ "-" ], data: restored, stdin: StringIO.new(out.string), stdout: StringIO.new, stderr: StringIO.new,
      environment: "production", migrate: -> { staged_under_data = restored.join("restore-staging").directory?; true }).run
    assert_equal 0, status
    assert staged_under_data, "archive restore should stage inside the data folder"
    assert_not restored.join("restore-staging").exist?, "restore-staging must be removed when restore ends"
  end

  test "a backup inside the data folder is neither made nor restored, by any name, and nothing is touched" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    alias_path = @scratch.join("alias")
    File.symlink(@data, alias_path)
    [ @data.join("backups/monday"), alias_path.join("backups/monday"), @data ].each do |inside|
      status, _, err = backup(inside)
      assert_equal 1, status, inside
      assert_match "is inside #{@data}", err
    end
    assert_not @data.join("backups").exist?

    assert_equal 0, backup(@scratch.join("made")).first
    FileUtils.mv(@scratch.join("made"), @data.join("kept"))
    [ @data.join("kept"), alias_path.join("kept") ].each do |inside|
      status, _, err = restore(inside, "--replace", data: @data)
      assert_equal 1, status
      assert_match "is inside #{@data}, which a restore replaces", err
    end
    assert_equal 1, restore(@data.join("kept"), "--replace", data: alias_path).first
    assert @data.join("kept/manifest.json").file?
    assert @data.join("production.sqlite3").file?
  end

  test "a restore that fails part way leaves the data as it was" do
    SQLite3::Database.new(@data.join("production.sqlite3").to_s).execute("CREATE TABLE rows (title TEXT)")
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("old file")
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("files/ab/abcd").write("newer file")
    @data.join("left over.txt").write("x")
    before = contents(@data)

    # While copying in (a full disk), and at each move of the swap.
    failing(FileUtils, :cp, 1) { assert_failed_restore }
    assert_equal before, contents(@data)
    6.times do |made| # the swap is written down, three things go out, two come in
      failing(File, :rename, made) { assert_failed_restore }
      assert_equal before, contents(@data), "failing at move #{made}"
    end

    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_equal [ "old file", false, false ], [ @data.join("files/ab/abcd").read, @data.join("left over.txt").exist?, @data.join("restore-staging").exist? ]
  end

  # Killed right after each rename: the first writes the swap down, the last
  # is the last thing to arrive.
  test "a restore killed while it swaps the data is undone by --undo, and until then nothing starts, backs up or restores" do
    make_ids
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("old file")
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("files/ab/abcd").write("newer file")
    @data.join("left over.txt").write("x")
    @data.join("lost+found").mkpath
    before = contents(@data)

    moves = 6
    (1..moves).each do |made|
      kill_restore_after(made)
      %w[swap.json .DS_Store].each { @data.join("restore-staging", "._#{it}").write("a Mac's own") }
      assert_unfinished
      assert_equal 1, restore(@scratch.join("backup"), "--replace", data: @data).first, "a second restore on top of it"
      assert_equal 1, backup(@scratch.join("half")).first

      # Stopped part way itself, it is run again.
      failing(File, :rename, 1) { restore_command("--undo") } if made > 2
      assert_equal [ 0, "" ], restore_command("--undo").values_at(0, 2), "killed after rename #{made}"
      FileUtils.rm_rf(@data.join("restore-staging")) # the Mac's files
      assert_equal before, contents(@data), "killed after rename #{made}"
    end

    status, _, err = restore_command("--undo")
    assert_equal [ 1, "datum: there is no unfinished restore in #{@data}.\n" ], [ status, err ]
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_equal "old file", @data.join("files/ab/abcd").read
  end

  test "a restore killed while it fills an empty data folder is unfinished too" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    FileUtils.rm_rf(@data)
    kill_restore_after(2)
    assert_unfinished
    assert_equal 0, restore_command("--undo").first
    assert_equal %w[.last-restore .restore-lock restore-staging], @data.children.map { it.basename.to_s }.sort, "only the copy that had arrived, set aside"
  end

  test "a restore interrupted between a move and the next line puts that move back" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("left over.txt").write("x")
    before = contents(@data)
    4.times do |made|
      calls = 0
      real = File.method(:rename)
      File.define_singleton_method(:rename) { |*args| real.call(*args).tap { raise Interrupt if (calls += 1) == made + 1 } }
      begin
        assert_raises(Interrupt) { restore(@scratch.join("backup"), "--replace", data: @data) }
      ensure
        File.define_singleton_method(:rename, real)
      end
      assert_equal before, contents(@data), "interrupted after rename #{made + 1}"
      assert_not @data.join("restore-staging").exist?
    end
  end

  test "an undo moves and deletes nothing when the record names anything but the restore's own folders and plain names" do
    outside = @scratch.join("victim")
    outside.join("inner").mkpath
    outside.join("kept.txt").write("kept")
    make_ids
    @data.join("left over.txt").write("x")
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(3)
    record = @data.join("restore-staging/swap.json")
    good = JSON.parse(record.read)
    @data.join("restore-staging/incoming-link").make_symlink(outside)
    @data.join("restore-staging/other").mkpath
    before = contents(@scratch)

    changed = [ outside.to_s, "../../victim", "..", ".", "", "incoming/../../../victim", "incoming-link", "incoming-gone", "other", good["replaced"], nil, 1, [] ].map { { "incoming" => it } }
    changed += [ outside.to_s, "../../victim", "..", "", good["incoming"], nil ].map { { "replaced" => it } }
    names = [ [ "../outside.txt" ], [ "../victim" ], [ ".." ], [ "." ], [ "" ], [ "a/b" ], [ "a\0b" ], [ "restore-staging" ], [ "Restore-Staging" ], [ nil ], [ 1 ], "a name", nil, {} ]
    changed += names.flat_map { |list| [ { "arriving" => list }, { "leaving" => list } ] }
    texts = changed.map { JSON.generate(good.merge(it)) } + [ "", "[]", "null", "3", "{}", record.read[0, 20], "\xff" ]
    texts.each do |text|
      record.binwrite(text)
      status, out, err = restore_command("--undo")
      assert_equal [ 1, "" ], [ status, out ], text
      assert_match(/\Adatum: the restore could not be undone: .+ Nothing was changed\. .+ new, empty data folder\.\n\z/, err, text)
      assert_equal before.except("data/restore-staging/swap.json"), contents(@scratch).except("data/restore-staging/swap.json"), text
      assert outside.join("inner").directory?, text
    end

    record.write(JSON.generate(good))
    assert_equal 0, restore_command("--undo").first
    assert_equal "x", @data.join("left over.txt").read
  end

  test "an undo sets aside a log SQLite left beside a database that arrived, so the old database is as it was" do
    make_ids
    queue = @data.join("production_queue.sqlite3")
    in_database(queue) { it.execute("CREATE TABLE jobs (id INTEGER)") }
    assert_equal 0, backup(@scratch.join("backup")).first
    before = contents(@data)
    kill_restore_after(1 + 2 * things.size) # written down, all out, all in
    kill_in_child do
      database = SQLite3::Database.new(queue.to_s)
      database.execute("PRAGMA journal_mode = WAL")
      database.execute("DROP TABLE jobs")
    end
    assert @data.join("production_queue.sqlite3-wal").size.positive?

    status, out, err = restore_command("--undo")
    assert_equal [ 0, "" ], [ status, err ]
    added = @data.glob("restore-staging/set-aside*/added").sole
    assert_includes out, "#{added}: production_queue.sqlite3-shm, production_queue.sqlite3-wal."
    assert_equal before, contents(@data).reject { |name, _| name.start_with?("restore-staging/") }
    assert_equal [ "jobs" ], in_database(queue) { it.execute("SELECT name FROM sqlite_schema").flatten }
  end

  test "an undo keeps the log of an old database that had not moved yet" do
    make_ids
    queue = @data.join("production_queue.sqlite3")
    in_database(queue) { it.execute("CREATE TABLE jobs (id INTEGER)") }
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(1)
    kill_in_child do
      database = SQLite3::Database.new(queue.to_s)
      database.execute("PRAGMA journal_mode = WAL")
      database.execute("CREATE TABLE later (id INTEGER)")
    end

    assert_equal 0, restore_command("--undo").first
    assert_equal %w[jobs later], in_database(queue) { it.execute("SELECT name FROM sqlite_schema").flatten.sort }
    assert_not @data.join("restore-staging").exist?
  end

  # The log left when datum is killed; what else opens the database folds it
  # in and deletes it, so the two fit together only as they were.
  test "an undo changes nothing when only one of an old database and its log had moved, and the other was changed since" do
    make_ids
    queue = @data.join("production_queue.sqlite3")
    in_database(queue) { it.execute("CREATE TABLE jobs (id INTEGER)") }
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_in_child do
      database = SQLite3::Database.new(queue.to_s)
      database.execute("PRAGMA journal_mode = WAL")
      database.execute("CREATE TABLE later (id INTEGER)")
    end
    old = contents(@data)

    { "production_queue.sqlite3-wal" => "production_queue.sqlite3", "production_queue.sqlite3" => "production_queue.sqlite3-wal" }.each do |moved, left|
      # Untouched, the ordinary undo.
      kill_restore_after_moving(moved)
      assert_equal [ 0, "" ], restore_command("--undo").values_at(0, 2)
      assert_equal old, contents(@data)

      kill_restore_after_moving(moved)
      # Written to, and closed cleanly.
      in_database(queue) { |db| db.transaction { 500.times { |id| db.execute("CREATE TABLE since#{id} (id INTEGER)") } } }
      changed = contents(@data)
      status, out, err = restore_command("--undo")
      assert_equal [ 1, "" ], [ status, out ]
      assert_match(/\Adatum: the restore could not be undone: #{left} was changed after the restore stopped, so it no longer fits #{moved} from before the restore, which is in \S+replaced\S+\. Nothing was changed\. .+ new, empty data folder\.\n\z/, err)
      assert_equal changed, contents(@data)

      # Back as they were, for the next.
      @data.glob("production_queue.sqlite3*").each(&:delete)
      FileUtils.rm_rf(@data.join("restore-staging"))
      old.each { |name, bytes| @data.join(name).binwrite(bytes) }
    end
  end

  test "an undo stopped between an old database and its log changes nothing when run again, once the one that is back was changed" do
    make_ids
    queue = @data.join("production_queue.sqlite3")
    in_database(queue) { it.execute("CREATE TABLE jobs (id INTEGER)") }
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_in_child do
      database = SQLite3::Database.new(queue.to_s)
      database.execute("PRAGMA journal_mode = WAL")
      database.execute("CREATE TABLE later (id INTEGER)")
    end
    old = contents(@data)

    { "production_queue.sqlite3" => "production_queue.sqlite3-wal", "production_queue.sqlite3-wal" => "production_queue.sqlite3" }.each do |back, waiting|
      stop_between = lambda do
        kill_in_child(after: 1 + things.size) do # everything is out, nothing in
          move_first(back)
          restore(@scratch.join("backup"), "--replace", data: @data)
        end
        kill_in_child do
          kill_after_moving(back)
          restore_command("--undo")
        end
        assert @data.join(back).exist?
        assert_not @data.join(waiting).exist?
      end

      # Untouched, the undo goes on where it stopped.
      stop_between.call
      assert_equal [ 0, "" ], restore_command("--undo").values_at(0, 2)
      assert_equal old, contents(@data)

      stop_between.call
      in_database(queue) { |db| db.transaction { 500.times { |id| db.execute("CREATE TABLE since#{id} (id INTEGER)") } } }
      changed = contents(@data)
      status, out, err = restore_command("--undo")
      assert_equal [ 1, "" ], [ status, out ]
      assert_match(/\Adatum: the restore could not be undone: #{back} was changed after the restore stopped, so it no longer fits #{waiting} from before the restore/, err)
      assert_equal changed, contents(@data)

      # Back as they were, for the next.
      @data.glob("production_queue.sqlite3*").each(&:delete)
      FileUtils.rm_rf(@data.join("restore-staging"))
      old.each { |name, bytes| @data.join(name).tap { it.dirname.mkpath }.binwrite(bytes) }
    end
  end

  test "an undo sets aside what was put in the data folder since, and can be stopped and run again" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first # holds no files
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("old file")
    @data.join("left over.txt").write("x")
    before = contents(@data)

    (0..6).each do |stopped| # three things are set aside, three go back
      kill_restore_after(1 + things.size) # everything is out, nothing in
      @data.join("files/cd").mkpath
      @data.join("files/cd/cdef").write("uploaded since")
      @data.join("production.sqlite3").write("made since")
      @data.join("new.txt").write("new")

      kill_in_child(after: stopped) { restore_command("--undo") } if stopped.positive?
      if stopped == 1 # something is put there again between the two
        @data.join("files").mkpath
        @data.join("files/again").write("again")
      end
      status, out, err = restore_command("--undo") if Datum::Restore::Swap.unfinished?(@data)
      assert_equal [ 0, "" ], [ status, err ], "stopped after rename #{stopped}"
      aside = @data.glob("restore-staging/set-aside*").sole
      assert_includes out, aside.to_s
      held = contents(aside.join("added"))
      assert_equal [ "uploaded since", "made since", "new" ], held.values_at("files/cd/cdef", "production.sqlite3", "new.txt")
      assert_equal "again", held.values.find { it == "again" } if stopped == 1
      assert_equal [ aside ], @data.join("restore-staging").children
      FileUtils.rm_rf(@data.join("restore-staging"))
      assert_equal before, contents(@data), "stopped after rename #{stopped}"
    end
  end

  test "an undo keeps what was saved in the restored copy, and can be stopped and run again" do
    make_ids
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("old file")
    assert_equal 0, backup(@scratch.join("backup")).first
    before = contents(@data)

    (0..6).each do |stopped| # two arrived, two go back, and the one more
      kill_restore_after(1 + 2 * things.size)
      @data.join("files/ab/new").write("uploaded since")
      in_database(@data.join("production.sqlite3")) { it.execute("INSERT INTO events DEFAULT VALUES") }
      @data.join("new.txt").write("new")
      kill_in_child(after: stopped) { restore_command("--undo") } if stopped.between?(1, 5)
      status, out, err = restore_command("--undo")

      assert_equal [ 0, "" ], [ status, err ], "stopped after rename #{stopped}"
      aside = @data.glob("restore-staging/set-aside*").sole
      assert_includes out, "The restored copy, with anything saved in it since, is in #{aside}/restored."
      assert_equal "uploaded since", aside.join("restored/files/ab/new").read
      assert_equal 1, in_database(aside.join("restored/production.sqlite3")) { it.get_first_value("SELECT count(*) FROM events") }
      assert_equal "new", aside.join("added/new.txt").read
      assert_equal [ aside ], @data.join("restore-staging").children
      FileUtils.rm_rf(@data.join("restore-staging"))
      assert_equal before, contents(@data), "stopped after rename #{stopped}"
    end
  end

  test "an undo changes nothing when the record leaves out something that was moved" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(1 + 2 * things.size)
    record = @data.join("restore-staging/swap.json")
    good = JSON.parse(record.read)
    before = contents(@data)
    [ { "leaving" => [], "arriving" => [] }, { "leaving" => [ "files" ], "arriving" => [ "files" ] } ].each do |lists|
      record.write(JSON.generate(good.merge(lists)))
      status, out, err = restore_command("--undo")
      assert_equal [ 1, "" ], [ status, out ]
      assert_match(/does not name "production\.sqlite3", which was\. Nothing was changed\./, err)
      assert_equal before.except("restore-staging/swap.json"), contents(@data).except("restore-staging/swap.json")
    end
  end

  test "a restore says which name in the data folder it cannot write down, and changes nothing" do
    skip "this system takes only UTF-8 names" unless RUBY_PLATFORM.include?("linux")

    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    File.write("#{@data}/bad\xFF.txt", "x")
    @data.join("fine é.txt").write("x")
    before = Dir.children(@data).sort_by(&:b)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 1, status
    assert_equal %(datum: the backup could not be restored: the name "bad\\xFF.txt" in the data folder is not valid UTF-8. Nothing was changed. Rename it, then restore again.\n), err
    assert_equal before, (Dir.children(@data) - [ ".restore-lock" ]).sort_by(&:b)
  end

  test "an undo changes nothing when an old database is nowhere to be found" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(3)
    @data.glob("restore-staging/replaced*/production.sqlite3").sole.delete
    before = contents(@data)
    status, _, err = restore_command("--undo")
    assert_equal 1, status
    assert_match "production.sqlite3 from before the restore is missing. Nothing was changed.", err
    assert_equal before, contents(@data)
  end

  test "an undo removes the archive a killed restore kept" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    before = contents(@data)
    kill_restore_after(2)
    @data.join("restore-staging/datum-restore1/backup").mkpath
    @data.join("restore-staging/datum-restore1/archive.tar").write("x")
    @data.join("restore-staging/.DS_Store").write("a Mac's own")
    assert_equal 0, restore_command("--undo").first
    assert_equal before, contents(@data)
    assert_not @data.join("restore-staging").exist?
  end

  test "an undo says what it set aside before it is over, so one that is stopped says it again" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(1 + 2 * things.size)
    real = File.method(:delete)
    said = @scratch.join("said")
    pid = fork do
      File.define_singleton_method(:delete) { |*args| real.call(*args).tap { Process.kill(:KILL, Process.pid) if args.first.to_s.end_with?("swap.json") } }
      said.open("w") { |out| Datum::Restore.new([ "--undo" ], data: @data, stdout: out, stderr: out, environment: "production").run }
    end
    Process.wait(pid)
    aside = @data.glob("restore-staging/set-aside*").sole
    assert_includes said.read, aside.to_s
    status, _, err = restore_command("--undo")
    assert_equal 1, status
    assert_match(/#{aside.basename}.*there is no unfinished restore/m, err)
  end

  test "a restore, a backup and a start say what an earlier restore left, and leave it there" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("restore-staging/._x").tap { it.dirname.mkpath }.write("a Mac's own")
    assert_equal "", backup(@scratch.join("quiet")).last
    @data.join("restore-staging/incoming1").mkpath
    @data.join("restore-staging/replaced1").mkpath
    @data.join("restore-staging/replaced1/old.txt").write("old")
    sentence = "datum: #{@data}/restore-staging holds what an earlier restore left (incoming1, replaced1). datum does not use it, and it takes up space. " \
               "If no restore is running and you need nothing in it, delete that folder.\n"

    assert_equal [ 0, sentence ], backup(@scratch.join("again")).values_at(0, 2)
    assert_equal [ 0, sentence ], restore(@scratch.join("backup"), "--replace", data: @data).values_at(0, 2)
    _, err, = Bundler.with_original_env { Open3.capture3({ "DATUM_DATA" => @data.to_s }, "bundle", "exec", "ruby", "-e", "require 'puma'; require 'puma/configuration'; Puma::Configuration.new(config_files: [ 'config/puma.rb' ]).load", chdir: Rails.root.to_s) }
    assert_equal sentence, err.lines.grep(/\Adatum: /).join
    assert_equal "old", @data.join("restore-staging/replaced1/old.txt").read
  end

  test "a restore killed before the swap leaves nothing unfinished" do
    make_ids
    @data.join("restore-staging/incoming1").mkpath
    @data.join("restore-staging/incoming1/half a copy").write("x")
    assert_not Datum::Restore::Swap.unfinished?(@data)
    assert_equal 0, backup(@scratch.join("backup")).first
  end

  RESTORED_TABLES = [
    *%w[sessions events].map { "CREATE TABLE IF NOT EXISTS #{it} (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL)" },
    "CREATE TABLE IF NOT EXISTS workspaces (id INTEGER PRIMARY KEY, feed_generation TEXT)",
    "INSERT OR IGNORE INTO workspaces VALUES (1, 'first')"
  ].freeze

  RESTORED_MEANWHILE = "datum: a restore was running while this backup was made, so the backup may not be whole. Make it again once the restore is over.\n".freeze

  test "a backup fails when a restore puts other data in place while it is made, and leaves nothing that can be restored" do
    two_databases_and_a_backup
    [ 1, 2, 3 ].each do |copied| # after the first database, the second, and the stored file
      target = @scratch.join("during-#{copied}")
      status, out, err = backup_with(target, after: copied) { assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first }
      assert_equal [ 1, "", RESTORED_MEANWHILE ], [ status, out, err ], "after #{copied}"
      assert_not target.join("manifest.json").exist?
    end
    assert_equal 0, backup(@scratch.join("after")).first
  end

  # Two, because a file system may give the files of the second the numbers the
  # first ones had (ext4 does, which CI's Linux runs on; a Mac's never does).
  test "a backup fails when two whole restores run while it is made" do
    two_databases_and_a_backup
    @scratch.join("other/files/ab").mkpath
    make_ids("other", events: 3)
    @scratch.join("other/files/ab/abcd").write("another file")
    assert_equal 0, backup(@scratch.join("other-backup"), data: @scratch.join("other")).first
    (1..3).each do |copied|
      status, _, err = backup_with(@scratch.join("twice-#{copied}"), after: copied) do
        2.times { assert_equal 0, restore(@scratch.join("other-backup"), "--replace", data: @data).first }
      end
      assert_equal [ 1, RESTORED_MEANWHILE ], [ status, err ], "after #{copied}"
      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    end
  end

  test "a backup fails when a restore fails and puts everything back while it is made" do
    two_databases_and_a_backup
    status, _, err = backup_with(@scratch.join("during"), after: 1) do
      failing(File, :rename, 2) { assert_failed_restore }
    end
    assert_equal [ 1, RESTORED_MEANWHILE ], [ status, err ]
    assert_equal 0, backup(@scratch.join("after")).first
  end

  test "a restore that has moved nothing yet does not fail a backup" do
    two_databases_and_a_backup
    status, = backup_with(@scratch.join("during"), after: 1) do
      assert_equal 1, restore(@scratch.join("nowhere"), "--replace", data: @data).first
      @data.join("restore-staging/incoming-now").mkpath
    end
    assert_equal 0, status
  end

  test "each restore and undo leaves a new mark, which is not backed up and is not data" do
    two_databases_and_a_backup
    mark = @data.join(Datum::Restore::Swap::MARK)
    assert_not mark.exist?
    marks = Array.new(2) { assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first; mark.read }
    kill_restore_after(1)
    assert_equal marks.last, mark.read
    assert_equal 0, restore_command("--undo").first
    marks << mark.read
    assert_equal 3, marks.uniq.size
    assert_equal 0, backup(@scratch.join("again")).first
    assert_not @scratch.join("again").join(mark.basename).exist?

    @data.children.each { FileUtils.rm_rf(it) unless it == mark }
    assert_equal 0, restore(@scratch.join("backup"), data: @data).first
  end

  # The restore is stopped at two moments, and let go again: its record is
  # written and nothing has moved, and all has moved and the record is to go.
  { "the record is written" => "swap.json.new", "the new mark is there" => "incoming-mark" }.each do |moment, renamed|
    test "a backup that starts, or ends, when #{moment} is refused" do
      two_databases_and_a_backup
      restore_paused_after(renamed) do
        status, _, err = backup(@scratch.join("starts"))
        assert_equal [ 1, "datum: #{Datum::Restore::Swap::UNFINISHED}.\n" ], [ status, err ]
      end
      at_the_last_check(@scratch.join("ends")) do |check|
        restore_paused_after(renamed) { assert_equal [ 1, RESTORED_MEANWHILE ], check.call }
      end
    end
  end

  # All was copied as the data moved. The restore gets from its last move to
  # its end between the backup's two last looks: the record first, then the mark.
  test "a backup's last check looks for the record before it reads the mark" do
    two_databases_and_a_backup
    at_the_last_check(@scratch.join("backup-2")) do |check|
      restore_paused_after("production.sqlite3", last: true) do |go_on|
        looks = []
        real = %i[unfinished? mark].to_h { [ it, Datum::Restore::Swap.method(it) ] }
        real.each do |name, method|
          Datum::Restore::Swap.define_singleton_method(name) do |data|
            method.call(data).tap { looks << name; go_on.call if looks.size == 1 }
          end
        end
        assert_equal [ 1, RESTORED_MEANWHILE ], check.call
        assert_equal :unfinished?, looks.first
      ensure
        real.each { |name, method| Datum::Restore::Swap.define_singleton_method(name, method) }
      end
    end
  end

  test "a backup names a mark it cannot read" do
    skip "root reads everything" if Process.uid.zero?
    two_databases_and_a_backup
    mark = @data.join(Datum::Restore::Swap::MARK)
    mark.write("a mark")
    mark.chmod(0o000)
    status, _, err = backup(@scratch.join("closed"))
    assert_equal [ 1, "datum: #{mark} cannot be read, so a backup cannot tell whether a restore is running. Let the user datum runs as read it.\n" ], [ status, err ]
  end

  test "a restore ending while a backup looks at its folder is not a folder that cannot be read" do
    two_databases_and_a_backup
    staging = @data.join("restore-staging")
    staging.join("incoming-now").mkpath
    # The names are read, and then it is all gone.
    real = Pathname.instance_method(:children)
    Pathname.define_method(:children) do |*args|
      real.bind_call(self, *args).tap { FileUtils.rm_rf(staging) if self == staging }
    end
    status, _, err = backup(@scratch.join("after"))
    assert_equal [ 0, "" ], [ status, err ]
  ensure
    Pathname.define_method(:children, real) if real
  end

  test "a backup names a folder of a restore's that it cannot read" do
    skip "root reads everything" if Process.uid.zero?
    two_databases_and_a_backup
    staging = @data.join("restore-staging")
    staging.join("incoming-now").mkpath
    [ 0o000, 0o400 ].each do |mode| # 0400: its names can be read, and nothing in it
      staging.chmod(mode)
      status, _, err = backup(@scratch.join("closed"))
      assert_equal [ 1, "datum: #{staging} cannot be read, so a backup cannot tell whether a restore is running. Let the user datum runs as read it.\n" ], [ status, err ]
    end
  ensure
    staging&.chmod(0o700)
  end

  test "a backup fails when a restore that was copying as it began puts its data in place" do
    two_databases_and_a_backup
    # The restore waits, its copy made, until the backup is part way.
    copied, go_on = Queue.new, Queue.new
    restoring = Thread.new do
      real = Datum::Restore::Swap.method(:new)
      Datum::Restore::Swap.define_singleton_method(:new) { |*args, **options| copied << true; go_on.pop; real.call(*args, **options) }
      restore(@scratch.join("backup"), "--replace", data: @data)
    end
    copied.pop
    status, _, err = backup_with(@scratch.join("during"), after: 1) { go_on << true; assert_equal 0, restoring.value.first }
    assert_equal 1, status
    assert err.end_with?(RESTORED_MEANWHILE), err
  ensure
    go_on << true
    restoring&.join
    Datum::Restore::Swap.singleton_class.remove_method(:new)
  end

  test "a backup fails when a restore is stopped part way while it is made, and adds nothing to the data folder" do
    two_databases_and_a_backup
    held = nil
    status, _, err = backup_with(@scratch.join("during"), after: 1) do
      kill_restore_after(1 + things.size) # everything is out, nothing in
      held = contents(@data)
    end
    assert_equal [ 1, RESTORED_MEANWHILE ], [ status, err ]
    assert_equal held, contents(@data)
  end

  test "a restore leaves the folder of a backup that is running, which goes with the backup" do
    two_databases_and_a_backup
    out, err = StringIO.new("".b), StringIO.new
    copied = 0
    during = lambda do
      next unless (copied += 1) == 1

      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
      assert_equal 1, @data.join("backup-staging").children.size
    end
    assert_equal 1, Datum::Backup.new([ "-" ], data: @data, stdout: out, stderr: err, progress: during).run
    assert_empty out.string
    assert_not @data.join("backup-staging").exist?
  end

  test "a backup sent as an archive fails when a restore puts other data in place before it is sent" do
    two_databases_and_a_backup
    out, err = StringIO.new("".b), StringIO.new
    test = self
    sent = 0
    out.define_singleton_method(:binmode) do
      test.assert_equal 0, test.send(:restore, test.instance_variable_get(:@scratch).join("backup"), "--replace", data: test.instance_variable_get(:@data)).first if (sent += 1) == 1
      super()
    end
    assert_equal 1, Datum::Backup.new([ "-" ], data: @data, stdout: out, stderr: err).run
    assert err.string.end_with?(RESTORED_MEANWHILE), err.string
  end

  test "what an earlier restore left does not fail a backup" do
    two_databases_and_a_backup
    @data.join("restore-staging/replaced-old").mkpath
    status, out, = backup(@scratch.join("whole"))
    assert_equal 0, status
    assert_match "Backed up 2 databases and 1 files", out
  end

  test "a second restore and an undo started while a restore runs change nothing and say so" do
    two_databases_and_a_backup
    running = "datum: another restore is running in #{@data}, so this one changed nothing. Wait until it has ended.\n"
    restore_paused_after("production.sqlite3", last: true) do |finish|
      held = contents(@data)
      assert_equal [ 1, "", running ], restore(@scratch.join("backup"), "--replace", data: @data)
      assert_equal [ 1, "", running ], restore_command("--undo")
      assert_equal held, contents(@data)
      finish.call
    end
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
  end

  test "the file a restore locks stays in the data folder, is no data and is in no backup" do
    two_databases_and_a_backup
    lock = @data.join(Datum::Restore::Swap::LOCK)
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    inode = lock.stat.ino
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_equal inode, lock.stat.ino, "a restore must not put another file in its place"
    assert_equal 0, backup(@scratch.join("second")).first
    assert_not @scratch.join("second", lock.basename).exist?

    @data.children.each { FileUtils.rm_rf(it) unless it == lock }
    assert_equal 0, restore(@scratch.join("backup"), data: @data).first, "a folder that holds only the lock is empty"
  end

  test "a restore that fails leaves no data folder where there was none, and an undo makes none" do
    new = @scratch.join("new")
    assert_equal 1, restore(@scratch.join("nothing"), data: new).first
    assert_not new.exist?
    err = StringIO.new
    assert_equal 1, Datum::Restore.new([ "--undo" ], data: new, stdout: StringIO.new, stderr: err).run
    assert_equal "datum: there is no unfinished restore in #{new}.\n", err.string
    assert_not new.exist?
  end

  test "a restore names a data folder it cannot lock" do
    skip "root opens everything" if Process.uid.zero?
    two_databases_and_a_backup
    lock = @data.join(Datum::Restore::Swap::LOCK)
    lock.write("")
    lock.chmod(0o000)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 1, status
    assert_match "#{@data} cannot be locked for a restore, so nothing was changed: Permission denied", err
    assert err.end_with?("Let the user datum runs as write to #{lock}.\n"), err

    FileUtils.rm_f(lock)
    lock.mkpath
    _, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert err.end_with?("Move the folder #{lock} away, then try again.\n"), err
  end

  test "a restore on a disk that never locks a file says so, not that another restore is running" do
    two_databases_and_a_backup
    lock, real = @data.join(Datum::Restore::Swap::LOCK).to_s, File.method(:open)
    File.define_singleton_method(:open) do |path, *args, **options, &block|
      raise Errno::EINVAL if path.to_s == lock

      real.call(path, *args, **options, &block)
    end
    before = contents(@data)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal [ 1, before ], [ status, contents(@data) ]
    assert_equal "datum: #{@data} cannot be locked for a restore, so nothing was changed: Invalid argument. " \
                 "Try again, or use a data folder on a disk that can lock files.\n", err
  ensure
    File.define_singleton_method(:open, real)
  end

  test "a backup of a data folder that is a file says so" do
    file = @scratch.join("file").tap { it.write("") }
    [ @scratch.join("backup").to_s, "-" ].each do |target|
      assert_equal [ 1, "", "datum: #{file} is not a folder, so there is no datum data to back up.\n" ], backup(target, data: file)
    end
  end

  test "a restore whose own folder is in use when it fails leaves it, and one that finds it going makes it again" do
    new = @scratch.join("new")
    real = Dir.method(:rmdir)
    Dir.define_singleton_method(:rmdir) { |path| File.write(File.join(path, "started"), "") if path.to_s == new.to_s; real.call(path) }
    status, _, err = restore(@scratch.join("nothing"), data: new)
    assert_equal [ 1, "datum: #{@scratch.join("nothing")} holds no manifest.json: it is not a datum backup.\n" ], [ status, err ]
    assert_equal [ "started" ], new.children.map { it.basename.to_s }
  ensure
    Dir.define_singleton_method(:rmdir, real)
  end

  test "a restore tries again when the lock's file cannot be opened because its folder is going" do
    two_databases_and_a_backup
    lock, tries, real = @data.join(Datum::Restore::Swap::LOCK).to_s, 0, File.method(:open)
    File.define_singleton_method(:open) do |path, *args, **options, &block|
      raise Errno::EINVAL if path.to_s == lock && (tries += 1) <= 2
      real.call(path, *args, **options, &block)
    end
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_equal 3, tries
  ensure
    File.define_singleton_method(:open, real)
  end

  test "a failed restore leaves nothing in an empty data folder that was there" do
    assert_equal 1, restore(@scratch.join("nothing"), data: @data).first
    assert_empty @data.children
  end

  test "the lock lasts as long as the migrations, even when the restore that started them is stopped" do
    skip "Windows gives a process no files" if Gem.win_platform?

    two_databases_and_a_backup
    # Its migrations say their number in a pipe, and hold that open until they end.
    pipe = @scratch.join("pipe").to_s
    File.mkfifo(pipe)
    restoring = fork do
      quiet = StringIO.new
      command = Datum::Restore.new([ @scratch.join("backup").to_s, "--replace" ], data: @data, stdout: quiet, stderr: quiet, environment: "production")
      command.define_singleton_method(:migration) { [ RbConfig.ruby, "-e", "f = File.open(ARGV[0], 'w'); f.puts($$); f.flush; sleep", pipe ] }
      command.run
    ensure
      exit!(1)
    end
    migrations = File.open(pipe)
    number = migrations.gets.to_i
    Process.kill(:KILL, restoring)
    Process.wait(restoring)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 1, status
    assert_match "another restore is running", err

    Process.kill(:KILL, number)
    number = nil
    assert_nil migrations.gets
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
  ensure
    Process.kill(:KILL, number) if number
    migrations&.close
  end

  test "a backup, a restore and an undo name what is where the mark goes, and change nothing" do
    two_databases_and_a_backup
    kill_restore_after(1)
    mark = @data.join(Datum::Restore::Swap::MARK)
    said = "#{mark} is not a file, and datum keeps a note of the last restore there. Nothing was changed. Move it away, then try again.\n"
    [ -> { mark.mkpath }, -> { File.symlink(mark, mark) } ].each do |make|
      make.call
      held = things
      assert_equal [ 1, "", "datum: the restore could not be undone: #{said}" ], restore_command("--undo")
      assert_equal held, things
      FileUtils.rm_rf(mark)
    end
    assert_equal 0, restore_command("--undo").first
    mark.delete
    [ -> { mark.mkpath }, -> { File.symlink(mark, mark) } ].each_with_index do |make, number|
      make.call
      held = contents(@data.join("files"))
      assert_equal [ 1, "", "datum: the backup could not be restored: #{said}" ], restore(@scratch.join("backup"), "--replace", data: @data)
      assert_equal [ 1, "", "datum: #{said}" ], backup(@scratch.join("marked-#{number}"))
      assert_equal held, contents(@data.join("files"))
      FileUtils.rm_rf(mark)
    end
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
  end

  test "a backup that looks while a restore has moved the data out says that a restore was running" do
    two_databases_and_a_backup
    looked = 0
    real = Datum::Restore::Swap.method(:unfinished?)
    at_the_moment = -> { @data.children.each { |it| FileUtils.mv(it, @scratch.join("away")) if it.extname == ".sqlite3" } }
    @scratch.join("away").mkpath
    Datum::Restore::Swap.define_singleton_method(:unfinished?) do |data|
      real.call(data).tap { at_the_moment.call if (looked += 1) == 1 } || looked > 2
    end
    assert_equal [ 1, "", RESTORED_MEANWHILE ], backup(@scratch.join("during"))
  ensure
    Datum::Restore::Swap.define_singleton_method(:unfinished?, real)
  end

  test "of restores started at the same moment one puts its backup in place, whole, and one that was killed keeps nobody out" do
    said, status = Open3.capture2e(RbConfig.ruby, Rails.root.join("scripts/restores-at-once.rb").to_s)
    assert status.success?, said
  end

  test "a restore has all it copied on the disk before it moves anything, and the moves before it deletes what was there" do
    make_ids
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("a file")
    assert_equal 0, backup(@scratch.join("backup")).first

    steps = steps_of { assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first }
    moved = steps.each_index.select { steps[it].first == :move && steps[it].last.start_with?("data/") && !steps[it].last.end_with?("swap.json") }
    flushed = steps[...moved.first].select { it.first == :flush }.map(&:last)
    %w[production.sqlite3 files/ab/abcd files/ab files].each do |name|
      assert flushed.any? { it.match?(%r{/incoming[^/]*/#{name}\z}) }, "#{name} is not flushed before the first move: #{steps}"
    end
    assert flushed.any? { it.match?(%r{/incoming[^/]*\z}) }
    assert_equal [ :flush, "data/restore-staging" ], steps[moved.first - 1] # the record's name
    recorded = steps.index { |kind, path| kind == :move && path.end_with?("swap.json") }
    assert_equal [ [ :flush, "data/restore-staging" ], [ :flush, "data" ] ], steps[(recorded - 2)...recorded], "the names the record relies on"

    after = steps[(moved.last + 1)..]
    done = after.index { |kind, path| kind == :delete && path.end_with?("swap.json") }
    assert_includes after[...done], [ :flush, "data" ]
    assert after[...done].any? { |kind, path| kind == :flush && path.match?(%r{/replaced[^/]*\z}) }
    gone = after.index { |kind, path| kind == :delete && path.match?(%r{/replaced[^/]*\z}) }
    assert_operator after.index([ :flush, "data/restore-staging" ]), :<, gone
  end

  test "an undo has the old data's place on the disk before it forgets the restore" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    kill_restore_after(2 + things.size)
    steps = steps_of { assert_equal 0, restore_command("--undo").first }
    moved = steps.rindex { |kind, path| kind == :move && path.start_with?("data/") }
    done = steps.index { |kind, path| kind == :delete && path.end_with?("swap.json") }
    assert_includes steps[moved...done], [ :flush, "data" ]
    aside = steps.index { |kind, path| kind == :move && path.include?("/set-aside") }
    assert_equal [ :flush, "data/restore-staging" ], steps[aside - 1], "the new folder's name, before anything goes into it"
    assert_match %r{/set-aside[^/]*\z}, steps[aside - 2].last
  end

  test "a restore whose last flush fails goes on, and keeps the data from before it" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("since.txt").write("since")
    migrated = false
    status, _, err = last_flush_failing do
      restore(@scratch.join("backup"), "--replace", data: @data, migrate: -> { migrated = true })
    end
    assert_equal [ 0, true ], [ status, migrated ], err
    replaced = @data.glob("restore-staging/replaced*").sole
    assert_match(/\Adatum: the disk did not confirm the last step \(Input\/output error.*\), so the data from before the restore was not deleted: it is in #{Regexp.escape(replaced.dirname.to_s)}\. /, err)
    assert_equal "since", replaced.join("since.txt").read
    assert_not @data.join("since.txt").exist?

    # The record is back after a power cut: the old data can still be put back.
    @data.join("restore-staging/swap.json").write(@record)
    status, _, err = restore_command("--undo")
    assert_equal 0, status, err
    assert_equal "since", @data.join("since.txt").read
  end

  test "an undo whose last flush fails says the old data is back, and deletes nothing" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("since.txt").write("since")
    kill_restore_after(2 + things.size)
    status, out, err = last_flush_failing { restore_command("--undo") }
    assert_equal 0, status, err
    assert_includes out, "The data in #{@data} is as it was before the restore."
    assert_includes err, "so the restore's folder was not deleted: it is in #{@data.join("restore-staging")}."
    assert_equal "since", @data.join("since.txt").read

    @data.join("restore-staging/swap.json").write(@record)
    status, _, err = restore_command("--undo")
    assert_equal 0, status, err
    assert_equal "since", @data.join("since.txt").read
  end

  test "a restore that fails, and whose last flush of putting the old data back fails too, says so and deletes nothing" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("since.txt").write("since")
    rename, failed = File.method(:rename), false
    status, _, err = last_flush_failing do
      File.define_singleton_method(:rename) do |from, to|
        if !failed && from.to_s.include?("/incoming")
          failed = true
          raise Errno::EIO
        end
        rename.call(from, to)
      end
      restore(@scratch.join("backup"), "--replace", data: @data)
    ensure
      File.define_singleton_method(:rename, rename)
    end
    assert_equal 1, status
    assert_match(/^datum: the disk did not confirm the last step \(Input\/output error.*\), so the restore's folder was not deleted: it is in #{Regexp.escape(@data.join("restore-staging").to_s)}\. /, err)
    assert_match(/^datum: the backup could not be restored: Input\/output error[^.]*\.$/, err)
    assert_equal "since", @data.join("since.txt").read
    assert @data.join("restore-staging").directory?

    # The record is back after a power cut: undo can still be run.
    @data.join("restore-staging/swap.json").write(@record)
    status, _, err = restore_command("--undo")
    assert_equal 0, status, err
    assert_equal "since", @data.join("since.txt").read
  end

  test "a restore that could not finish putting the old data back is still undone by --undo" do
    make_ids
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("since.txt").write("since")
    sync = Datum::Restore::Swap.method(:sync)
    begin
      Datum::Restore::Swap.define_singleton_method(:sync) do |file|
        data = Pathname.new(file.path)
        raise Errno::EIO if data.join("restore-staging/swap.json").exist?

        sync.call(file)
      end
      status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
      assert_equal 1, status
      assert_match(/^datum: the backup could not be restored: Input\/output error.*\. The data from before it is not all back\. Run bin\/datum restore --undo to put it back\.\n\z/, err)
    ensure
      Datum::Restore::Swap.define_singleton_method(:sync, sync)
    end
    assert_empty @data.glob("restore-staging/replaced*").sole.children, "all of it was moved back"

    status, _, err = restore_command("--undo")
    assert_equal 0, status, err
    assert_equal "since", @data.join("since.txt").read
  end

  test "a backup with read-only files is restored, and they stay read-only" do
    make_ids
    @data.join("files/ab").mkpath
    @data.join("files/ab/abcd").write("a file")
    SQLite3::Database.new(@data.join("production_queue.sqlite3").to_s) { it.execute("CREATE TABLE jobs (id)") }
    assert_equal 0, backup(@scratch.join("backup")).first
    names = %w[files/ab/abcd production_queue.sqlite3]
    names.each { @scratch.join("backup", it).chmod(0o400) }

    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 0, status, err
    assert_equal "a file", @data.join("files/ab/abcd").read
    assert_equal [ 0o400, 0o400 ], names.map { @data.join(it).stat.mode & 0o777 }
  end

  test "a drive's write error stops a restore, and only an order it does not know gets the plain flush" do
    swap = Datum::Restore::Swap
    added = !swap.const_defined?(:FULL_FLUSH, false) && swap.const_set(:FULL_FLUSH, 51)
    drive = Struct.new(:answer, :plain) do
      def fcntl(_order) = raise(answer)
      def fsync = self.plain = true
    end
    [ Errno::EIO, Errno::ENOSPC ].each do |error|
      file = drive.new(error)
      assert_raises(error) { swap.sync(file) }
      assert_nil file.plain
    end
    [ Errno::ENOTSUP, Errno::EINVAL, Errno::ENOTTY ].each { |error| assert drive.new(error).tap { swap.sync(it) }.plain }
  ensure
    swap.send(:remove_const, :FULL_FLUSH) if added
  end

  test "on a Mac the drive is told to write out all it holds, and a disk that refuses gets the plain flush" do
    skip "a Mac's own order" unless RUBY_PLATFORM.include?("darwin")

    asked = []
    File.open(@scratch.join("file"), "w") do |file|
      file.define_singleton_method(:fcntl) { |*order| asked << order; super(*order) }
      file.define_singleton_method(:fsync) { asked << :fsync; super() }
      Datum::Restore::Swap.sync(file)
      assert_equal [ [ 51 ] ], asked

      asked.clear
      file.define_singleton_method(:fcntl) { |*order| asked << order; raise Errno::ENOTSUP }
      Datum::Restore::Swap.sync(file)
      assert_equal [ [ 51 ], :fsync ], asked
    end
  end

  private
    # The data folder holds two databases and a stored file, and backup a backup of them.
    def two_databases_and_a_backup
      make_ids
      in_database(@data.join("production_queue.sqlite3")) { it.execute("CREATE TABLE jobs (id INTEGER)") }
      @data.join("files/ab").mkpath
      @data.join("files/ab/abcd").write("a file")
      assert_equal 0, backup(@scratch.join("backup")).first
    end

    # A restore stopped right after the file of that name was moved (last: the
    # one that arrives, after every other), while the block runs, and then let
    # go; the block may do that itself.
    def restore_paused_after(name, last: false)
      paused, go_on, rename = Queue.new, Queue.new, File.method(:rename)
      names = Datum::Restore::Swap.method(:names)
      Datum::Restore::Swap.define_singleton_method(:names) { |folder| names.call(folder).sort_by { it == name ? 1 : 0 } } if last
      File.define_singleton_method(:rename) do |from, to|
        rename.call(from, to).tap do
          if from.to_s.end_with?("/#{name}") && (!last || from.to_s.include?("/incoming"))
            paused << true
            go_on.pop
          end
        end
      end
      restoring = Thread.new { restore(@scratch.join("backup"), "--replace", data: @data).first }
      paused.pop
      finish = -> { go_on << true; assert_equal 0, restoring.value }
      yield finish
    ensure
      finish&.call
      File.define_singleton_method(:rename, rename)
      Datum::Restore::Swap.define_singleton_method(:names, names)
    end

    # A backup that has copied everything (the secret key is the last) and
    # looks for a restore one last time once check is called: answers its
    # status and what it said.
    def at_the_last_check(target)
      @data.join("secret_key_base").write("key")
      ready, go_on, err = Queue.new, Queue.new, StringIO.new
      copy = FileUtils.method(:cp)
      FileUtils.define_singleton_method(:cp) do |from, to, **options|
        copy.call(from, to, **options).tap { (ready << true; go_on.pop) if to.to_s == target.join("secret_key_base").to_s }
      end
      backing_up = Thread.new { Datum::Backup.new([ target.to_s ], data: @data, stdout: StringIO.new, stderr: err).run }
      ready.pop
      yield -> { go_on << true; [ backing_up.value, err.string ] }
    ensure
      go_on << true
      backing_up&.join
      FileUtils.define_singleton_method(:cp, copy)
    end

    # A backup into target that runs the block once it has copied that many things.
    def backup_with(target, after:)
      out, err = StringIO.new, StringIO.new
      copied = 0
      progress = -> { yield if (copied += 1) == after }
      [ Datum::Backup.new([ target.to_s ], data: @data, stdout: out, stderr: err, progress: progress).run, out.string, err.string ]
    end

    # Runs the block with the flush after the record is deleted failing once.
    # Keeps what the record said in @record.
    def last_flush_failing
      delete, sync = File.method(:delete), Datum::Restore::Swap.method(:sync)
      gone = false
      File.define_singleton_method(:delete) do |*paths|
        delete.call(*paths).tap { gone = true if paths.first.to_s.end_with?("/swap.json") }
      end
      forget = Datum::Restore::Swap.instance_method(:forget)
      test = self
      Datum::Restore::Swap.define_method(:forget) { test.instance_variable_set(:@record, @record.read); forget.bind_call(self) }
      Datum::Restore::Swap.define_singleton_method(:sync) do |file|
        gone ? (gone = false; raise Errno::EIO) : sync.call(file)
      end
      yield
    ensure
      File.define_singleton_method(:delete, delete)
      Datum::Restore::Swap.define_singleton_method(:sync, sync)
      Datum::Restore::Swap.define_method(:forget, forget)
      Datum::Restore::Swap.send(:private, :forget)
    end

    # What the block flushes to the disk, moves (to where) and deletes, in order.
    def steps_of
      steps, scratch = [], @scratch
      named = ->(path) { Pathname.new(path).relative_path_from(scratch).to_s }
      sync = Datum::Restore::Swap.method(:sync)
      Datum::Restore::Swap.define_singleton_method(:sync) { |file| sync.call(file).tap { steps << [ :flush, named.(file.path) ] } }
      real = { rename: File.method(:rename), delete: File.method(:delete), rm_rf: FileUtils.method(:rm_rf) }
      File.define_singleton_method(:rename) { |from, to| real[:rename].call(from, to).tap { steps << [ :move, named.(to) ] } }
      File.define_singleton_method(:delete) { |*paths| real[:delete].call(*paths).tap { paths.each { steps << [ :delete, named.(it) ] } } }
      FileUtils.define_singleton_method(:rm_rf) { |path, **options| steps << [ :delete, named.(path) ]; real[:rm_rf].call(path, **options) }
      yield
      steps
    ensure
      Datum::Restore::Swap.define_singleton_method(:sync, sync)
      %i[rename delete].each { File.define_singleton_method(it, real[it]) }
      FileUtils.define_singleton_method(:rm_rf, real[:rm_rf])
    end

    # One active webhook with a delivery waiting and one being sent.
    def make_webhook
      SQLite3::Database.new(@data.join("production.sqlite3").to_s) do |db|
        db.execute("CREATE TABLE webhooks (id INTEGER PRIMARY KEY, disabled_at TEXT, disabled_reason TEXT, updated_at TEXT)")
        db.execute("CREATE TABLE deliveries (id INTEGER PRIMARY KEY, webhook_id INTEGER, state TEXT, next_attempt_at TEXT, updated_at TEXT)")
        db.execute("INSERT INTO webhooks (id) VALUES (1)")
        db.execute("INSERT INTO deliveries (id, webhook_id, state) VALUES (10, 1, 'pending'), (11, 1, 'sending')")
      end
    end

    # Why it is off (nil while on), and its deliveries' states.
    def webhook_in(folder)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        return [ db.get_first_value("SELECT disabled_reason FROM webhooks"), *db.execute("SELECT state FROM deliveries ORDER BY id").flatten ]
      end
    end

    # Adds that many sessions and events; answers the highest id of each.
    def make_ids(folder = "data", sessions: 0, events: 0)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        RESTORED_TABLES.each { |sql| db.execute(sql) }
        db.transaction do
          { "sessions" => sessions, "events" => events }.each { |table, count| count.times { db.execute("INSERT INTO #{table} DEFAULT VALUES") } }
        end
      end
      ids_in(folder)
    end

    # What a restore moves out of the data folder: all but its own.
    def things = @data.children.reject { Datum::Restore::Swap::NOT_DATA.include?(it.basename.to_s) }

    def ids_in(folder)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        return %w[sessions events].to_h { |table| [ table, db.get_first_value("SELECT max(id) FROM #{table}").to_i ] }
      end
    end

    def generation_in(folder)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) { |db| return db.get_first_value("SELECT feed_generation FROM workspaces") }
    end

    def contents(dir) = dir.glob("**/*").select(&:file?).to_h { [ it.relative_path_from(dir).to_s, it.binread ] }

    def assert_failed_restore
      status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
      assert_equal 1, status
      assert_match "the backup could not be restored: ", err
    end

    def kill_restore_after(made)
      kill_in_child(after: made) { restore(@scratch.join("backup"), "--replace", data: @data) }
    end

    # Killed right after that one of the old files moved, and before its other
    # half: which of the two moves first is up to the folder's order.
    def kill_restore_after_moving(name)
      kill_in_child do
        move_first(name)
        kill_after_moving(name)
        restore(@scratch.join("backup"), "--replace", data: @data)
      end
    end

    # In a process of its own: that file is moved before the others.
    def move_first(name)
      real = Datum::Restore::Swap.method(:names)
      Datum::Restore::Swap.define_singleton_method(:names) { |folder| real.call(folder).sort_by { it == name ? 0 : 1 } }
    end

    # In a process of its own: killed once that file has moved.
    def kill_after_moving(name)
      rename = File.method(:rename)
      File.define_singleton_method(:rename) { |from, to| rename.call(from, to).tap { Process.kill(:KILL, Process.pid) if from.to_s.end_with?("/#{name}") } }
    end

    # Runs the block in a process of its own, killed as nothing can be caught:
    # right after that many renames, or once the block is done.
    def kill_in_child(after: nil)
      pid = fork do
        calls = 0
        real = File.method(:rename)
        File.define_singleton_method(:rename) { |*args| real.call(*args).tap { Process.kill(:KILL, Process.pid) if (calls += 1) == after } }
        yield
        after ? exit!(0) : Process.kill(:KILL, Process.pid)
      end
      assert_equal Signal.list["KILL"], Process.wait2(pid).last.termsig
    end

    def in_database(path)
      database = SQLite3::Database.new(path.to_s)
      yield database
    ensure
      database&.close
    end

    # The real commands say what to run, and make nothing.
    def assert_unfinished
      held = contents(@data)
      env = { "RAILS_ENV" => "development", "DATUM_DATA" => @data.to_s }
      _, err, status = Bundler.with_original_env { Open3.capture3(env, RbConfig.ruby, "bin/rails", "db:prepare", chdir: Rails.root.to_s) }
      assert_not status.success?
      assert_equal "datum: #{Datum::Restore::Swap::UNFINISHED}.\n", err.lines.grep(/\Adatum: /).join
      assert_equal held, contents(@data)
    end

    def restore_command(*argv)
      out, err = StringIO.new, StringIO.new
      [ Datum::Restore.new(argv, data: @data, stdout: out, stderr: err, environment: "production", migrate: -> { true }).run, out.string, err.string ]
    end

    # Runs the block with object's method failing once, after `made` calls.
    def failing(object, name, made)
      calls = 0
      real = object.method(name)
      object.define_singleton_method(name) do |*args, **options|
        raise Errno::ENOSPC if (calls += 1) == made + 1

        real.call(*args, **options)
      end
      yield
    ensure
      object.define_singleton_method(name, real)
    end

    def backup(target, data: @data)
      out, err = StringIO.new, StringIO.new
      [ Datum::Backup.new([ target.to_s ], data: data, stdout: out, stderr: err).run, out.string, err.string ]
    end

    # Restores from bytes sent through a real pipe, as a shell's < does (a
    # pipe cannot seek: a StringIO would hide that).
    def restore_from(bytes, data:, environment: "production")
      out, err = StringIO.new, StringIO.new
      reader, writer = IO.pipe
      [ reader, writer ].each(&:binmode)
      sender = Thread.new do
        writer.write(bytes)
      ensure
        writer.close
      end
      status = Datum::Restore.new([ "-" ], data: data, stdin: reader, stdout: out, stderr: err, environment: environment, migrate: -> { true }).run
      sender.join
      reader.close
      [ status, out.string, err.string ]
    end

    def restore(source, *flags, data:, environment: "production", migrate: -> { true })
      out, err = StringIO.new, StringIO.new
      [ Datum::Restore.new([ source.to_s, *flags ], data: data, stdout: out, stderr: err, environment: environment, migrate: migrate).run, out.string, err.string ]
    end

    # Runs a command from the app in development against its own data folder.
    # Development dumps the schema after migrating: SCHEMA sends it to the
    # scratch folder, never over db/schema.rb that other tests are loading.
    def run!(env, *command)
      env = { "RAILS_ENV" => "development", "SCHEMA" => @scratch.join("schema.rb").to_s }.merge(env)
      out, err, status = Bundler.with_original_env do
        Open3.capture3(env, RbConfig.ruby, *command, chdir: Rails.root.to_s)
      end
      assert status.success?, "#{command.join(" ")}: #{err}"
      out
    end
end

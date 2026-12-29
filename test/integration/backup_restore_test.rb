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

  # M15: Docker's backup is an archive on standard output, written by the
  # shell that runs the command, so it belongs to whoever ran it.
  # Session and event ids are given out in order, and a backup remembers where
  # they were: without moving them on, the ids given out after the backup are
  # given out again, to other people's sessions and to other events.
  test "session and event ids given out after the backup are never given out again, and its sessions end" do
    make_ids(sessions: 1)
    assert_equal 0, backup(@scratch.join("backup")).first # taken before any event
    given_out = make_ids(sessions: 3, events: 5)

    { "fresh" => [], "data" => [ "--replace" ] }.each do |folder, flags|
      status, out, err = restore(@scratch.join("backup"), *flags, data: @scratch.join(folder))
      assert_equal 0, status, err
      assert_match "Everyone is signed out", out
      assert_equal 0, ids_in(folder)["sessions"], "a session ended since the backup does not come back"
      assert_past given_out, folder
    end
  end

  test "ids stay apart across restores at one moment, and across a clock that moved less than the ids did" do
    freeze_time do
      make_ids(sessions: 1, events: 1)
      assert_equal 0, backup(@scratch.join("backup")).first
      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
      given_out = make_ids(sessions: 2, events: 2_000)
      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
      assert_past given_out, "data"
      travel(-1.day) # a clock set back
      given_out = make_ids(sessions: 2, events: 2)
      assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
      assert_past given_out, "data"
    end
    firsts = %w[one two three].map do |folder| # the replaced data is gone: only the clock and chance tell them apart
      freeze_time { assert_equal 0, restore(@scratch.join("backup"), data: @scratch.join(folder)).first }
      make_ids(folder, sessions: 1, events: 1)
    end
    %w[sessions events].each { |table| assert_equal 3, firsts.map { it[table] }.uniq.size, table }
  end

  test "two restores of a backup whose ids are ahead of the clock never give out the same ids" do
    make_ids(sessions: 1, events: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    make_ids(sessions: 8, events: 8)
    assert_equal 0, backup(@scratch.join("again")).first
    travel(-1.hour) # a clock set back
    firsts = %w[one two].map do |folder|
      assert_equal 0, restore(@scratch.join("again"), data: @scratch.join(folder)).first
      travel(3.seconds)
      make_ids(folder, sessions: 1, events: 1)
    end
    %w[sessions events].each { |table| assert_operator (firsts[0][table] - firsts[1][table]).abs, :>, 8, table }
  end

  test "ids are moved on and sessions ended before the data is in place, whatever the migrations do" do
    make_ids(sessions: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    given_out = make_ids(sessions: 3, events: 3)
    { "false" => -> { false }, "raised" => -> { raise Errno::ENOSPC }, "killed" => -> { raise Interrupt } }.each do |folder, migrate|
      out, err = StringIO.new, StringIO.new
      restore = Datum::Restore.new([ @scratch.join("backup").to_s ], data: @scratch.join(folder), stdout: out, stderr: err, environment: "production", migrate: migrate)
      folder == "killed" ? assert_raises(Interrupt) { restore.run } : assert_equal(1, restore.run)
      assert_equal 0, ids_in(folder)["sessions"], folder
      assert_past given_out, folder
    end
  end

  test "a table the migrations make, or make anew, goes on from the moved ids too" do
    make_ids(sessions: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    given_out = make_ids(sessions: 3, events: 3)
    SQLite3::Database.new(@scratch.join("backup/production.sqlite3").to_s) { it.execute("DROP TABLE events") } # from before there were events
    manifest = JSON.parse(@scratch.join("backup/manifest.json").read)
    manifest["files"].each { it["sha256"] = Digest::SHA256.file(@scratch.join("backup", it["path"])).hexdigest }
    @scratch.join("backup/manifest.json").write(JSON.generate(manifest))
    migrate = lambda do
      SQLite3::Database.new(@data.join("production.sqlite3").to_s) do |db|
        db.execute("DROP TABLE sessions")
        ID_TABLES.each { |sql| db.execute(sql) }
      end
      true
    end
    out, err = StringIO.new, StringIO.new
    assert_equal 0, Datum::Restore.new([ @scratch.join("backup").to_s, "--replace" ], data: @data, stdout: out, stderr: err, environment: "production", migrate: migrate).run, err.string
    assert_past given_out, "data"
  end

  test "a restore replaces a database that cannot be read" do
    make_ids(sessions: 1)
    assert_equal 0, backup(@scratch.join("backup")).first
    @data.join("production.sqlite3").write("not a database at all" * 100)
    status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
    assert_equal 0, status, err
    assert_past({ "sessions" => 1, "events" => 0 }, "data")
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
    5.times do |made| # three things go out, two come in
      failing(File, :rename, made) { assert_failed_restore }
      assert_equal before, contents(@data), "failing at move #{made}"
    end

    assert_equal 0, restore(@scratch.join("backup"), "--replace", data: @data).first
    assert_equal [ "old file", false, false ], [ @data.join("files/ab/abcd").read, @data.join("left over.txt").exist?, @data.join("restore-staging").exist? ]
  end

  ID_TABLES = %w[sessions events].map { "CREATE TABLE IF NOT EXISTS #{it} (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL)" }.freeze

  private
    # Adds that many sessions and events; answers the highest id of each.
    def make_ids(folder = "data", sessions: 0, events: 0)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        ID_TABLES.each { |sql| db.execute(sql) }
        db.transaction do
          { "sessions" => sessions, "events" => events }.each { |table, count| count.times { db.execute("INSERT INTO #{table} DEFAULT VALUES") } }
        end
      end
      ids_in(folder)
    end

    def ids_in(folder)
      SQLite3::Database.new(@scratch.join(folder, "production.sqlite3").to_s) do |db|
        return %w[sessions events].to_h { |table| [ table, db.get_first_value("SELECT max(id) FROM #{table}").to_i ] }
      end
    end

    # The next session and event in folder have ids past those given out.
    def assert_past(given_out, folder)
      made = make_ids(folder, sessions: 1, events: 1)
      given_out.each { |table, last| assert_operator made[table], :>, last, "#{table} in #{folder}" }
    end

    def contents(dir) = dir.glob("**/*").select(&:file?).to_h { [ it.relative_path_from(dir).to_s, it.binread ] }

    def assert_failed_restore
      status, _, err = restore(@scratch.join("backup"), "--replace", data: @data)
      assert_equal 1, status
      assert_match "the backup could not be restored: ", err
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

    def restore(source, *flags, data:, environment: "production")
      out, err = StringIO.new, StringIO.new
      [ Datum::Restore.new([ source.to_s, *flags ], data: data, stdout: out, stderr: err, environment: environment, migrate: -> { true }).run, out.string, err.string ]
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

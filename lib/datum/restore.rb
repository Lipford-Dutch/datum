require "digest"
require "fileutils"
require "json"
require "optparse"
require "securerandom"
require "sqlite3"
require "time"
require "tmpdir"
require "rubygems/package"
require_relative "version"
require_relative "data_path"
require_relative "backup"

module Datum
  # `bin/datum restore <dir> [--replace]` (M15): puts a backup made by
  # `bin/datum backup` back into the data folder (Datum.data_path). It checks
  # every file against the manifest's checksums first and changes nothing if
  # one is missing or different. The data folder must be empty (or not yet
  # made, or hold only a secret key: a new Docker volume), unless --replace
  # is given, which puts the backup in its place: the backup is copied in
  # beside the data first and the two are swapped once it is whole, so a
  # restore that fails leaves the data as it was. A backup inside the data
  # folder is refused. Then it runs the migrations (bin/rails db:prepare), so a backup from an older
  # version of datum is brought up to this one. Everyone is signed out, and no
  # session or event id is given out twice (next_ids). Stop the app before restoring.
  # Returns the exit status.
  class Restore
    STAGING = "restore-staging".freeze
    LOST_AND_FOUND = "lost+found".freeze # a disk's own folder, not ours to move
    NEVER_REUSED = %w[sessions events].freeze # tables whose ids are kept outside the database
    # Wide enough that two restores' ids do not meet, and small enough for
    # hundreds of restores before an id is past what JSON's numbers hold (2**53).
    ID_STEP = 2**44
    PAUSED_REASON = "Paused on restore. Switch it back on if this install should send to it.".freeze
    USAGE = "Usage: bin/datum restore <backup folder, or - for a tar archive on standard input> [--replace] [--keep-connections] " \
            "(--replace deletes the data already in DATUM_DATA first; --keep-connections leaves active webhooks on)".freeze

    def initialize(argv, data: Datum.data_path, stdin: $stdin, stdout: $stdout, stderr: $stderr, migrate: nil, environment: nil)
      @argv, @data, @stdin, @stdout, @stderr = argv.dup, Pathname.new(data), stdin, stdout, stderr
      @environment = environment || (ENV["RAILS_ENV"].to_s.empty? ? "development" : ENV["RAILS_ENV"])
      @migrate = migrate || -> { system({ "DATUM_DATA" => @data.to_s }, File.expand_path("../../bin/rails", __dir__), "db:prepare", out: File::NULL) }
    end

    def run
      replace = false
      keep_connections = false
      OptionParser.new do |opts|
        opts.on("--replace") { replace = true }
        opts.on("--keep-connections") { keep_connections = true }
      end.parse!(@argv)
      return usage unless @argv.size == 1
      return from_archive(replace, keep_connections) if @argv.first == "-"

      source = Pathname.new(@argv.first).expand_path
      return fail("#{source} is inside #{@data}, which a restore replaces. Move the backup somewhere else first") if Datum.inside?(source, @data)

      restore(source, replace, keep_connections)
    rescue OptionParser::ParseError => error
      @stderr.puts "datum: #{error.message}", USAGE
      2
    end

    private
      NOT_AN_ARCHIVE = "standard input is not a datum backup's archive".freeze

      # A tar archive from bin/datum backup - on standard input: kept in a
      # file first (the reader needs to seek, and a pipe cannot), unpacked
      # into a folder of its own under the data folder (like Backup#staging,
      # so a container's small temporary layer is never filled), restored from
      # there, then removed.
      def from_archive(replace, keep_connections)
        existed = @data.exist?
        Dir.mktmpdir("datum-restore", staging) do |root|
          archive = File.join(root, "archive.tar")
          @stdin.binmode if @stdin.respond_to?(:binmode)
          File.open(archive, "wb", 0o600) { IO.copy_stream(@stdin, it) }
          stage = File.join(root, "backup")
          Dir.mkdir(stage, 0o700)
          File.open(archive, "rb") { |file| unpack(file, stage) or return fail(NOT_AN_ARCHIVE) }
          return fail(NOT_AN_ARCHIVE) unless File.file?(File.join(stage, Backup::MANIFEST))

          restore(Pathname.new(stage), replace, keep_connections)
        end
      rescue Gem::Package::Error, ArgumentError, EOFError
        fail(NOT_AN_ARCHIVE)
      ensure
        remove_empty_dir(@staging)
        remove_empty_dir(@data) unless existed
      end

      def staging
        @staging = @data.join(STAGING)
        FileUtils.mkdir_p(@staging, mode: 0o700)
        @staging.to_s
      rescue SystemCallError
        @staging = nil
      end

      def remove_empty_dir(dir)
        Dir.rmdir(dir) if dir&.directory?
      rescue SystemCallError
        nil
      end

      # Answers false for an entry that would land outside stage.
      def unpack(file, stage)
        Gem::Package::TarReader.new(file).each do |entry|
          name = entry.full_name.delete_prefix("./")
          next if name.empty? || name == "."
          return false if name.start_with?("/") || name.split("/").include?("..")

          path = File.join(stage, name)
          if entry.directory?
            FileUtils.mkdir_p(path, mode: 0o700)
          elsif entry.file?
            FileUtils.mkdir_p(File.dirname(path), mode: 0o700)
            File.open(path, "wb", 0o600) { IO.copy_stream(entry, it) }
          end
        end
        true
      end

      def restore(source, replace, keep_connections)
        manifest = read_manifest(source) or return 1
        problem = check(source, manifest) and return fail(problem)
        if holds_data? && !replace
          return fail("#{@data} already holds data. Restore into an empty DATUM_DATA, or add --replace to delete what is there first")
        end
        ids = put_in_place(source, manifest, replace)
        migrated = @migrate.call
        move_ids_on(database_in(@data), ids)
        return fail("the files are back, but the migrations did not run. Run bin/rails db:prepare to see why") unless migrated

        paused = keep_connections ? 0 : pause_webhooks
        @stdout.puts "Restored the backup made by datum #{manifest["datum"]} on #{manifest["made_at"]} into #{@data}."
        @stdout.puts "Everyone is signed out: sign in again with the password from when the backup was made."
        if paused.positive?
          @stdout.puts "Paused #{paused} active #{paused == 1 ? "webhook" : "webhooks"} (pass --keep-connections to leave them on)."
        end
        0
      rescue SystemCallError, SQLite3::Exception => error
        fail("the backup could not be restored: #{error.message}")
      end

      def database_in(folder) = folder.join("#{@environment}.sqlite3")

      # The ids given out since the backup was made are in browsers' session
      # cookies and in agents' places in the events feed, and the backup would
      # give them out again: a cookie would open whoever's session got its
      # number next, and a feed read from the old place would skip new events.
      # So each table goes on past the highest id the backup or the data it
      # replaces gave out, past the time in microseconds, for when that data
      # is gone (a lost disk), and then by a random step. The step is added
      # last, so two restores of one backup part whatever the clock says.
      def next_ids(*databases)
        clock = (Time.now.to_r * 1_000_000).to_i
        used = databases.map { highest_ids(it) }
        NEVER_REUSED.to_h { |table| [ table, [ clock, *used.filter_map { it[table] } ].max + SecureRandom.random_number(1..ID_STEP) ] }
      end

      # The highest id each table has given out, or {} when the database is
      # missing or cannot be read (what a restore may be there to repair).
      def highest_ids(path)
        return {} unless path.file?

        database = SQLite3::Database.new(path.to_s, readonly: true)
        database.busy_timeout = 5_000
        NEVER_REUSED.select { table?(database, it) }.to_h { [ it, highest_id(database, it) ] }
      rescue SQLite3::Exception
        {}
      ensure
        database&.close
      end

      def highest_id(database, table)
        given_out = database.get_first_value("SELECT max(seq) FROM sqlite_sequence WHERE name = ?", [ table ]) if table?(database, "sqlite_sequence")
        [ given_out.to_i, database.get_first_value("SELECT max(id) FROM #{table}").to_i ].max
      end

      def table?(database, name)
        !database.get_first_value("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [ name ]).nil?
      end

      # Done to the copy before it takes the data's place, so nothing that
      # fails afterwards leaves the old numbering, and again once the
      # migrations ran, which may have made a table anew. The backup's
      # sessions end: one signed out since it was made must not come back.
      def move_ids_on(path, ids, end_sessions: false)
        return unless path.file?

        database = SQLite3::Database.new(path.to_s)
        database.busy_timeout = 5_000
        return unless table?(database, "sqlite_sequence")

        database.transaction do
          database.execute("DELETE FROM sessions") if end_sessions && table?(database, "sessions")
          ids.each do |table, id| # a table the migrations are still to make takes its number from here too
            id = [ id, highest_id(database, table) ].max if table?(database, table)
            database.execute("DELETE FROM sqlite_sequence WHERE name = ?", [ table ])
            database.execute("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", [ table, id ])
          end
        end
      ensure
        database&.close
      end

      def pause_webhooks
        db_path = @data.join("#{@environment}.sqlite3")
        return 0 unless db_path.file?

        database = SQLite3::Database.new(db_path.to_s)
        database.busy_timeout = 5_000
        tables = database.execute("SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('webhooks', 'deliveries')").flatten
        return 0 unless tables.include?("webhooks")

        now = Time.now.utc.strftime("%Y-%m-%d %H:%M:%S.%6N")
        paused_ids = []
        database.transaction do
          paused_ids = database.execute("SELECT id FROM webhooks WHERE disabled_at IS NULL").flatten
          if paused_ids.any?
            database.execute(
              "UPDATE webhooks SET disabled_at = ?, disabled_reason = ?, updated_at = ? WHERE disabled_at IS NULL",
              [ now, PAUSED_REASON, now ]
            )
            if tables.include?("deliveries")
              placeholders = Array.new(paused_ids.size, "?").join(", ")
              database.execute(
                "UPDATE deliveries SET state = 'stopped', next_attempt_at = NULL, updated_at = ? " \
                "WHERE webhook_id IN (#{placeholders}) AND state IN ('pending', 'sending')",
                [ now, *paused_ids ]
              )
            end
          end
        end
        paused_ids.size
      ensure
        database&.close
      end

      # Anything but a secret key (a new Docker volume's) or our own staging folder is data.
      def holds_data?
        @data.exist? && (@data.children.map { it.basename.to_s } - [ Backup::SECRET, STAGING ]).any?
      end

      def read_manifest(source)
        file = source.join(Backup::MANIFEST)
        return fail("#{source} holds no #{Backup::MANIFEST}: it is not a datum backup") && nil unless file.file?

        manifest = JSON.parse(file.read)
        return manifest if manifest.is_a?(Hash) && manifest["files"].is_a?(Array) && manifest["datum"].is_a?(String)

        fail("#{file} is not a datum backup's manifest") && nil
      rescue JSON::ParserError
        fail("#{file} is not a datum backup's manifest") && nil
      end

      # A sentence for the first problem, or nil when the backup is whole.
      def check(source, manifest)
        return "this backup was made by datum #{manifest["datum"]}, newer than this one (#{Datum::VERSION}). Update datum first" if newer?(manifest["datum"])

        expected_db = "#{@environment}.sqlite3"
        unless manifest["files"].any? { it["path"].to_s == expected_db }
          return "this backup holds no #{expected_db} database for the #{@environment} environment"
        end

        manifest["files"].each do |entry|
          path = entry["path"].to_s
          return "the manifest names #{path.inspect}, which is outside the backup" if path.empty? || path.start_with?("/") || path.split("/").include?("..")

          file = source.join(path)
          return "#{path} is missing from the backup" unless file.file?
          return "#{path} does not match its checksum: the backup is damaged" unless Digest::SHA256.file(file).hexdigest == entry["sha256"]
        end
        nil
      end

      def newer?(version)
        Gem::Version.new(version) > Gem::Version.new(Datum::VERSION)
      rescue ArgumentError
        true
      end

      # Copies the backup in beside the data, then swaps them. The data it
      # replaces goes only once the backup is in its place.
      # Answers the ids the tables go on from.
      def put_in_place(source, manifest, replace)
        existed = @data.exist?
        staging = @data.join(STAGING)
        FileUtils.mkdir_p(staging, mode: 0o700)
        incoming = Pathname.new(Dir.mktmpdir("incoming", staging))
        replaced = Pathname.new(Dir.mktmpdir("replaced", staging))
        copy(source, manifest, incoming)
        ids = next_ids(database_in(@data), database_in(incoming))
        move_ids_on(database_in(incoming), ids, end_sessions: true)
        swap(incoming, replaced, replace)
        FileUtils.rm_rf(replaced)
        ids
      ensure
        FileUtils.rm_rf(incoming) if incoming
        remove_empty_dir(replaced) # with data in it (a swap that could not be undone), it stays
        remove_empty_dir(staging)
        remove_empty_dir(@data) unless existed
      end

      # Every move is a rename on one disk. Whatever stops them (an error, an
      # interrupt), the ones made are undone.
      def swap(incoming, replaced, replace)
        moved = []
        arriving = incoming.children.map { it.basename.to_s }
        leaving = @data.children.reject { [ STAGING, LOST_AND_FOUND ].include?(it.basename.to_s) }
        leaving.select! { arriving.include?(it.basename.to_s) } unless replace
        moves = leaving.map { [ it, replaced.join(it.basename) ] } + incoming.children.map { [ it, @data.join(it.basename) ] }
        moves.each do |from, to|
          File.rename(from, to)
          moved << [ from, to ]
        end
      rescue Exception
        moved.reverse_each { |from, to| File.rename(to, from) }
        raise
      end

      def copy(source, manifest, target)
        manifest["files"].each do |entry|
          destination = target.join(entry["path"])
          FileUtils.mkdir_p(destination.dirname)
          FileUtils.cp(source.join(entry["path"]), destination, preserve: true)
        end
      end

      def usage
        @stderr.puts USAGE
        2
      end

      def fail(message)
        @stderr.puts "datum: #{message}."
        1
      end
  end
end

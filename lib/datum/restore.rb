require "digest"
require "fileutils"
require "json"
require "optparse"
require "sqlite3"
require "time"
require "tmpdir"
require "rubygems/package"
require_relative "version"
require_relative "data_path"
require_relative "backup"
require_relative "restore/swap"
require_relative "restore/lock"

module Datum
  # `bin/datum restore <dir> [--replace]` (M15): puts a backup made by
  # `bin/datum backup` back into the data folder (Datum.data_path). It checks
  # every file against the manifest's checksums first and changes nothing if
  # one is missing or different. The data folder must be empty (or not yet
  # made, or hold only a secret key: a new Docker volume), unless --replace
  # is given, which puts the backup in its place: the backup is copied in
  # beside the data first and the two are swapped once it is whole, so a
  # restore that fails before then leaves the data as it was. A backup inside
  # the data folder is refused. Then it runs the migrations (bin/rails
  # db:prepare), so a backup from an older version of datum is brought up to
  # this one; when they fail, the backup is already in place with its webhooks
  # paused and its rules' webhook calls held, and the message says what to
  # run. `bin/datum restore --undo` puts back the data of a restore stopped
  # while it swapped the two (Swap). Everyone is signed out, and the events
  # feed gets a new generation (Api::Events). Stop the app before restoring.
  # Returns the exit status.
  class Restore
    PAUSED_REASON = "Paused on restore. Switch it back on if this install should send to it.".freeze
    USAGE = "Usage: bin/datum restore <backup folder, or - for a tar archive on standard input> [--replace] [--keep-connections] " \
            "(--replace deletes the data already in DATUM_DATA first; --keep-connections leaves active webhooks and rules' webhook calls on)\n" \
            "       bin/datum restore --undo (puts back the data from before a restore that was stopped part way)".freeze

    def initialize(argv, data: Datum.data_path, stdin: $stdin, stdout: $stdout, stderr: $stderr, migrate: nil, environment: nil)
      @argv, @data, @stdin, @stdout, @stderr = argv.dup, Pathname.new(data), stdin, stdout, stderr
      @environment = environment || (ENV["RAILS_ENV"].to_s.empty? ? "development" : ENV["RAILS_ENV"])
      @migrate = migrate || -> { system({ "DATUM_DATA" => @data.to_s }, *migration, out: File::NULL, **shared_lock) }
    end

    def run
      replace = false
      keep_connections = false
      undo = false
      OptionParser.new do |opts|
        opts.on("--replace") { replace = true }
        opts.on("--keep-connections") { keep_connections = true }
        opts.on("--undo") { undo = true }
      end.parse!(@argv)
      if undo
        return usage unless @argv.empty? && !replace && !keep_connections

        return @data.directory? ? alone { undo_unfinished } : undo_unfinished
      end
      return usage unless @argv.size == 1

      alone { start(replace, keep_connections) }
    rescue OptionParser::ParseError => error
      @stderr.puts "datum: #{error.message}", USAGE
      2
    end

    private
      def migration = [ File.expand_path("../../bin/rails", __dir__), "db:prepare" ]

      # The migrations get the locked file too, so the lock lasts until they
      # end even when this process is stopped before them. So a process a
      # migration starts and leaves running has the lock too, and keeps every
      # other restore out until it ends. (Windows gives a process no files but
      # the standard ones.)
      def shared_lock = Gem.win_platform? ? {} : { @lock => @lock }

      # Runs the block while no other restore can run in the data folder.
      def alone(&block)
        Lock.hold(@data) do |file|
          @lock = file
          block.call
        end
      rescue Lock::Taken
        fail("another restore is running in #{@data}, so this one changed nothing. Wait until it has ended")
      rescue SystemCallError => error
        raise if @lock

        file = @data.join(Swap::LOCK)
        advice = case error
        when Errno::EACCES, Errno::EPERM, Errno::EROFS then "Let the user datum runs as write to #{file}"
        when Errno::EISDIR then "Move the folder #{file} away, then try again"
        else "Try again, or use a data folder on a disk that can lock files"
        end
        fail("#{@data} cannot be locked for a restore, so nothing was changed: #{error.message}. #{advice}")
      end

      def start(replace, keep_connections)
        return fail(Swap::UNFINISHED) if Swap.unfinished?(@data)

        mention_leftovers
        return from_archive(replace, keep_connections) if @argv.first == "-"

        source = Pathname.new(@argv.first).expand_path
        return fail("#{source} is inside #{@data}, which a restore replaces. Move the backup somewhere else first") if Datum.inside?(source, @data)

        restore(source, replace, keep_connections)
      end

      # Puts back what an unfinished swap moved, then removes the copies it was
      # bringing in; the backup they came from is untouched.
      def undo_unfinished
        unless Swap.unfinished?(@data)
          mention_leftovers
          return fail("there is no unfinished restore in #{@data}")
        end

        swap = Swap.unfinished(@data)
        swap.undo do
          @stdout.puts swap.aside_notice if swap.aside_notice
          @stdout.flush
        end
        if swap.unsure
          mention_unsure(swap, "the restore's folder")
        else
          FileUtils.rm_rf(swap.incoming)
          remove_empty_dir(swap.replaced)
          clear_staging
        end
        @stdout.puts "The data in #{@data} is as it was before the restore. Restore again, or start datum."
        0
      rescue Swap::Broken, SystemCallError => error
        fail("the restore could not be undone: #{error.message}")
      end

      def mention_leftovers
        left = Swap.leftovers(@data)
        @stderr.puts "datum: #{left}." if left
      end

      # Nothing is deleted when the disk did not confirm the last step (Swap#unsure).
      def mention_unsure(swap, kept)
        @stderr.puts "datum: the disk did not confirm the last step (#{swap.unsure.message}), so #{kept} was not deleted: it is in " \
                     "#{swap.replaced.dirname}. Check the disk. Delete that folder once datum works and you do not need it."
      end

      # What a restore that was killed left (the archive it read, copies), and
      # the files a Mac adds. Never what was replaced or set aside.
      def clear_staging
        staging = @data.join(STAGING)
        staging.children.each { FileUtils.rm_rf(it) if it.basename.to_s.match?(/\A(incoming|datum-restore)|#{Swap::MACS}/) }
        remove_empty_dir(staging)
      end

      NOT_AN_ARCHIVE = "standard input is not a datum backup's archive".freeze

      # A tar archive from bin/datum backup - on standard input: kept in a
      # file first (the reader needs to seek, and a pipe cannot), unpacked
      # into a folder of its own under the data folder (like Backup#staging,
      # so a container's small temporary layer is never filled), restored from
      # there, then removed.
      def from_archive(replace, keep_connections)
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
        Swap.refuse_no_mark(@data)
        manifest = read_manifest(source) or return 1
        problem = check(source, manifest) and return fail(problem)
        if holds_data? && !replace
          return fail("#{@data} already holds data. Restore into an empty DATUM_DATA, or add --replace to delete what is there first")
        end
        paused = held = 0
        last_event = put_in_place(source, manifest, replace) do |database|
          paused, held = pause_webhooks(database), hold_rule_calls(database) unless keep_connections
        end
        return not_up_to_date(keep_connections) unless bring_up_to_date(last_event)

        @stdout.puts "Restored the backup made by datum #{manifest["datum"]} on #{manifest["made_at"]} into #{@data}."
        @stdout.puts "Everyone is signed out: sign in again with the password from when the backup was made."
        if paused.positive?
          @stdout.puts "Paused #{paused} active #{paused == 1 ? "webhook" : "webhooks"} (pass --keep-connections to leave them on)."
        end
        if held.positive?
          @stdout.puts "Held the webhook calls of #{held} #{held == 1 ? "rule" : "rules"}: #{held == 1 ? "it calls" : "they call"} nothing " \
                       "until someone presses \"Turn calls back on\" on the rule's page (pass --keep-connections to leave them on)."
        end
        0
      rescue Swap::Broken, SystemCallError, SQLite3::Exception => error
        undo = ". The data from before it is not all back. Run bin/datum restore --undo to put it back" if Swap.unfinished?(@data) && !error.is_a?(Swap::Broken)
        fail("the backup could not be restored: #{error.message}#{undo}")
      end

      # Runs the migrations; false when they, or what follows them, fail.
      def bring_up_to_date(last_event)
        migrated = @migrate.call
        go_on_from(database_in(@data), last_event)
        migrated
      rescue SystemCallError, SQLite3::Exception => error
        @stderr.puts "datum: #{error.message}."
        false
      end

      def not_up_to_date(keep_connections)
        fail("the backup is in place with its webhooks #{keep_connections ? "and rules as they were" : "paused and its rules' webhook calls held"}, but its databases could not be brought up to date. " \
             "Keep datum stopped, run bin/rails db:prepare to see why, and start datum once that succeeds")
      end

      def database_in(folder) = folder.join("#{@environment}.sqlite3")

      # Events go on from the highest id known: the backup's or that of the
      # data it replaces, so an agent's place in the feed is not given out
      # again. When that data is gone or cannot be read (what a restore may be
      # there to repair), the feed's new generation tells the agent instead.
      def last_event_in(path)
        return 0 unless path.file?

        database = SQLite3::Database.new(path.to_s, readonly: true)
        database.busy_timeout = 5_000
        last_event(database)
      rescue SQLite3::Exception
        0
      ensure
        database&.close
      end

      def last_event(database)
        given_out = database.get_first_value("SELECT max(seq) FROM sqlite_sequence WHERE name = 'events'") if has?(database, "sqlite_sequence")
        kept = database.get_first_value("SELECT max(id) FROM events") if has?(database, "events")
        [ given_out.to_i, kept.to_i ].max
      end

      def has?(database, table, column = nil)
        columns = database.execute("SELECT name FROM pragma_table_info(?)", [ table ]).flatten
        column ? columns.include?(column) : columns.any?
      end

      # Done to the copy before it takes the data's place, so nothing that
      # fails afterwards leaves it undone. The backup's sessions end (one
      # signed out since it was made must not come back), its webhooks are
      # paused (the block, given the open database), and the events feed
      # gets a new generation; a backup from before there were generations
      # gets one from the migration that adds them.
      def renew(path, last_event)
        go_on_from(path, last_event) do |database|
          database.execute("DELETE FROM sessions") if has?(database, "sessions")
          database.execute("UPDATE workspaces SET feed_generation = lower(hex(randomblob(16)))") if has?(database, "workspaces", "feed_generation")
          yield database
        end
      end

      # The next event's id is past last_event and every one the database has
      # given out; answers the last of them. Again once the migrations ran:
      # they may have made the table, or made it anew.
      def go_on_from(path, last_event)
        return last_event unless path.file?

        database = SQLite3::Database.new(path.to_s)
        database.busy_timeout = 5_000
        database.transaction do
          yield database if block_given?
          next unless has?(database, "sqlite_sequence")

          last_event = [ last_event, last_event(database) ].max
          database.execute("DELETE FROM sqlite_sequence WHERE name = 'events'")
          database.execute("INSERT INTO sqlite_sequence (name, seq) VALUES ('events', ?)", [ last_event ])
        end
        last_event
      ensure
        database&.close
      end

      # Answers how many it paused. Runs inside renew's transaction.
      def pause_webhooks(database)
        return 0 unless has?(database, "webhooks")

        now = Time.now.utc.strftime("%Y-%m-%d %H:%M:%S.%6N")
        if has?(database, "deliveries")
          database.execute(
            "UPDATE deliveries SET state = 'stopped', next_attempt_at = NULL, updated_at = ? " \
            "WHERE webhook_id IN (SELECT id FROM webhooks WHERE disabled_at IS NULL) AND state IN ('pending', 'sending')", [ now ]
          )
        end
        database.execute("UPDATE webhooks SET disabled_at = ?, disabled_reason = ?, updated_at = ? WHERE disabled_at IS NULL", [ now, PAUSED_REASON, now ])
        database.changes
      end

      # The rules that call a webhook call nothing until a person
      # turns their calls back on (Rule#calls_held?); their waiting deliveries,
      # the ones with no webhook, stop. Those switched off are held too, for
      # when they are switched on. Answers how many it held.
      def hold_rule_calls(database)
        return 0 unless has?(database, "rules", "action_settings")

        now = Time.now.utc.strftime("%Y-%m-%d %H:%M:%S.%6N")
        if has?(database, "deliveries")
          database.execute("UPDATE deliveries SET state = 'stopped', next_attempt_at = NULL, updated_at = ? " \
            "WHERE webhook_id IS NULL AND state IN ('pending', 'sending')", [ now ])
        end
        database.execute("UPDATE rules SET action_settings = json_set(action_settings, '$.calls_held', json('true')), updated_at = ? WHERE action = 'webhook'", [ now ])
        database.changes
      end

      # Anything but a secret key (a new Docker volume's) or our own staging folder is data.
      def holds_data?
        @data.exist? && (@data.children.map { it.basename.to_s } - [ Backup::SECRET, STAGING, Swap::MARK, Swap::LOCK ]).any?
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
      # Answers the id the events go on from. The block pauses the webhooks.
      def put_in_place(source, manifest, replace, &pause)
        staging = @data.join(STAGING)
        FileUtils.mkdir_p(staging, mode: 0o700)
        incoming = Pathname.new(Dir.mktmpdir("incoming", staging))
        replaced = Pathname.new(Dir.mktmpdir("replaced", staging))
        copy(source, manifest, incoming)
        last_event = renew(database_in(incoming), last_event_in(database_in(@data)), &pause)
        swap = Swap.new(@data, incoming, replaced, *moves(incoming, replace))
        swap.run
        swap.unsure ? mention_unsure(swap, "the data from before the restore") : FileUtils.rm_rf(replaced)
        last_event
      rescue SystemCallError
        mention_unsure(swap, "the restore's folder") if swap&.unsure # the old data is back, but for that
        raise
      ensure
        @stderr.puts "datum: #{swap.aside_notice}" if swap&.aside_notice
        # A swap that could not be undone needs both folders for --undo.
        unless Swap.unfinished?(@data) || swap&.unsure
          FileUtils.rm_rf(incoming) if incoming
          remove_empty_dir(replaced)
        end
        remove_empty_dir(staging)
      end

      # The names that leave the data folder, and those that arrive in it.
      def moves(incoming, replace)
        arriving = Swap.names(incoming)
        leaving = Swap.names(@data) - Swap::NOT_DATA # a backup running now removes its own folder
        [ replace ? leaving : leaving & arriving, arriving ]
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

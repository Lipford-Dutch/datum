require "digest"
require "fileutils"
require "json"
require "time"
require "tmpdir"
require "rubygems/package"
require "sqlite3"
require_relative "version"
require_relative "restore/swap"
require_relative "data_path"

module Datum
  # `bin/datum backup <dir>` (M15): a consistent copy of the data folder
  # (Datum.data_path) into dir, which must be new or empty. Each SQLite
  # database is copied with SQLite's online backup, which reads one
  # snapshot of it while the app goes on reading and writing; then the
  # stored files and the secret key file, if there is one. manifest.json
  # names the datum version and each file's size and SHA-256, which
  # `bin/datum restore` checks before it puts anything back.
  #
  # The backup's folders are 0700 and its files 0600: only the user who made
  # it can read them.
  #
  # The databases are copied first and the files after them, twice over:
  # files added since the first pass are copied on the second, so every file
  # a copied database names is there (one deleted meanwhile was copied on
  # the first pass). A restore that moves the data meanwhile fails the backup.
  # Returns the exit status.
  class Backup
    MANIFEST = "manifest.json".freeze
    DATABASES = "*.sqlite3".freeze
    FILES = "files".freeze
    SECRET = "secret_key_base".freeze
    STAGING = "backup-staging".freeze
    LOCK = ".lock".freeze

    # A restore was running while the backup was made.
    class Restored < StandardError
      def initialize
        super("a restore was running while this backup was made, so the backup may not be whole. Make it again once the restore is over")
      end
    end

    USAGE = "Usage: bin/datum backup <folder> (a new or empty folder), or bin/datum backup - (a tar archive on standard output)".freeze

    # progress: called after each database and file copied, so a long
    # backup made in the app shows it is alive (WorkspaceExport, #54).
    def initialize(argv, data: Datum.data_path, stdout: $stdout, stderr: $stderr, progress: nil)
      @argv, @data, @stdout, @stderr, @progress = argv, Pathname.new(data), stdout, stderr, progress
    end

    def run
      return usage unless @argv.size == 1
      return fail("#{@data} is not a folder, so there is no datum data to back up") if @data.exist? && !@data.directory?

      staging, mark = @data.join(Restore::STAGING), @data.join(Restore::Swap::MARK)
      closed = staging if closed? { staging.children.each(&:lstat) }
      closed ||= mark if closed? { mark.read if mark.file? }
      return fail("#{closed} cannot be read, so a backup cannot tell whether a restore is running. Let the user datum runs as read it") if closed

      Restore::Swap.refuse_no_mark(@data)
      @mark = Restore::Swap.mark(@data)
      return fail(Restore::Swap::UNFINISHED) if Restore::Swap.unfinished?(@data)

      left = Restore::Swap.leftovers(@data)
      @stderr.puts "datum: #{left}." if left

      clear_stale_staging
      return stream if @argv.first == "-"

      target = Pathname.new(@argv.first).expand_path
      return fail("#{target} is inside #{@data}, the data it would copy. Back up into a folder outside it") if Datum.inside?(target, @data)

      write_to(target, report: @stdout)
    rescue Restore::Swap::Broken => error
      fail(error.message)
    end

    private
      # The backup as a tar archive on standard output (bin/datum backup -):
      # written to a folder of its own first (staging), then sent, then removed. Docker
      # uses it: the file is made by the shell that runs the command, so it
      # belongs to that user, whatever user datum runs as in the container.
      # Written by RubyGems' own tar code, not a tar program: the same archive
      # everywhere, with no extended attributes (macOS's tar adds some that
      # its own tar then cannot restore). Folders are 0700, files 0600.
      def stream
        with_stage do |stage|
          folder = Pathname.new(stage).join("backup")
          status = write_to(folder, report: @stderr)
          return status unless status.zero?

          @stdout.binmode if @stdout.respond_to?(:binmode)
          Gem::Package::TarWriter.new(@stdout) do |tar|
            folder.glob("**/*").sort.each do |path|
              name = path.relative_path_from(folder).to_s
              if path.directory?
                tar.mkdir(name, 0o700)
              else
                tar.add_file_simple(name, 0o600, path.size) { |io| path.open("rb") { IO.copy_stream(it, io) } }
              end
            end
          end
        end
        @stdout.flush
        refuse_restored
        0
      rescue Restored => error
        fail(error.message)
      rescue Errno::ENOENT => error
        restored? ? fail(Restored.new.message) : raise(error)
      ensure
        remove_empty_staging(@staging)
      end

      # Windows renames or removes a file that is open only when it was opened
      # with these (Ruby passes the second on only with the first). Nothing elsewhere.
      SHARED = File::BINARY | File::SHARE_DELETE

      # A folder of this backup's own, locked for as long as it is there, so
      # another backup starting or ending meanwhile (clear_stale_staging)
      # leaves it alone: the lock is held before it has the name others look
      # for, and let go only once the folder is gone.
      def with_stage
        stage = make_stage
        lock = File.open(File.join(stage, "#{LOCK}.new"), File::CREAT | File::RDWR | SHARED, 0o600)
        lock.flock(File::LOCK_EX | File::LOCK_NB)
        File.rename(lock.path, File.join(stage, LOCK))
        yield stage
      ensure
        FileUtils.rm_rf(stage) if stage
        lock&.close
        FileUtils.rm_rf(stage) if stage # where an open file cannot be removed (Windows)
      end

      STAGE_TRIES = 100

      # Made again when another backup, ending, removed the empty folder it goes in
      # (macOS may say EINVAL, Windows EACCES while it goes).
      def make_stage
        tries = 0
        begin
          Dir.mktmpdir("datum-backup", staging)
        rescue Errno::ENOENT, Errno::EINVAL, *(Errno::EACCES if Gem.win_platform?)
          (tries += 1) < STAGE_TRIES ? retry : raise
        end
      end

      # Remove staging folders left by backups that were killed hard (SIGKILL,
      # OOM) without touching any folder whose .lock is held by a live backup.
      def clear_stale_staging
        root = @data.join(STAGING)
        return unless root.directory?

        root.children.each do |entry|
          next unless entry.directory?

          sweep_staging_entry(entry)
        end
        remove_empty_staging(root)
      rescue SystemCallError
        nil
      end

      def sweep_staging_entry(entry)
        lock_path = entry.join(LOCK)
        if lock_path.file?
          File.open(lock_path, File::RDWR | SHARED) do |lock|
            FileUtils.rm_rf(entry) if lock.flock(File::LOCK_EX | File::LOCK_NB)
          end
        elsif entry.join("backup").exist? || (Time.now - entry.mtime) > 10
          # A backup starting just now is locked before it makes that folder: look again.
          FileUtils.rm_rf(entry) unless lock_path.file?
        end
      rescue SystemCallError
        nil
      end

      def remove_empty_staging(dir)
        Dir.rmdir(dir) if dir&.directory?
      rescue SystemCallError
        nil
      end

      # Where the copy waits before it is sent: beside the data, on the disk
      # that already holds it and was sized for it (in a container the
      # temporary folder is the image's own small layer). Nothing in it is
      # ever part of a backup. The temporary folder when that cannot be made.
      def staging
        @staging = @data.join(STAGING)
        FileUtils.mkdir_p(@staging, mode: 0o700)
        @staging.to_s
      rescue SystemCallError
        @staging = nil
      end

      def write_to(target, report:)
        return fail("#{target} is not empty. Back up into a new or empty folder") if target.exist? && !target.empty?
        unless @data.directory? && databases.any?
          return fail(restored? ? Restored.new.message : "there is no datum data in #{@data}")
        end

        FileUtils.mkdir_p(target, mode: 0o700)
        File.chmod(0o700, target)
        entries = databases.map { copy_database(it, target) }
        entries += copy_files(target)
        entries += copy_files(target, skip: entries.map { it["path"] })
        entries << copy_plain(@data.join(SECRET), target) if @data.join(SECRET).file?
        # This look, after the last copy, is what makes the backup safe: a
        # restore that moves something only later touched nothing copied here.
        refuse_restored
        write_manifest(target, entries)
        report.puts "Backed up #{databases.size} databases and #{entries.count { it["path"].start_with?("#{FILES}/") }} files#{" to #{target}" unless report == @stderr}."
        0
      rescue Restored => error
        fail(error.message)
      rescue SystemCallError, SQLite3::Exception => error
        fail(restored? ? Restored.new.message : "the backup could not be written: #{error.message}")
      end

      # Whether a restore moved anything since the start: its record is there
      # until all is moved, and then a new mark is (in that order: Swap::MARK).
      def restored? = Restore::Swap.unfinished?(@data) || Restore::Swap.mark(@data) != @mark

      # Whether what the block reads is there and may not be read. Tried, not
      # asked: a restore may make or remove it meanwhile, which is not that.
      def closed?
        yield
        false
      rescue Errno::EACCES
        true
      rescue Errno::ENOENT, Errno::ENOTDIR
        false
      end

      def refuse_restored
        raise Restored if restored?
      end

      def databases = @databases ||= @data.glob(DATABASES).select(&:file?).sort

      def copy_database(source, target)
        destination = target.join(source.basename)
        from = SQLite3::Database.new(source.to_s, readwrite: true) # never made anew when a restore has just moved it
        from.busy_timeout = 5_000
        to = SQLite3::Database.new(destination.to_s)
        backup = SQLite3::Backup.new(to, "main", from, "main")
        copy_pages(backup, source)
        backup.finish
        to.close
        from.close
        @progress&.call
        entry(destination, target)
      end

      BUSY_TRIES = 100

      # step answers with a result code and never raises: done ends it, a
      # database busy with a writer is tried again for a while, and anything
      # else (a full disk, a failed write) stops the backup with its reason.
      def copy_pages(backup, source)
        codes = SQLite3::Constants::ErrorCode
        busy = 0
        loop do
          case code = backup.step(-1)
          when codes::DONE then return
          when codes::OK then next
          when codes::BUSY, codes::LOCKED
            raise SQLite3::BusyException, "#{source.basename} stayed busy" if (busy += 1) > BUSY_TRIES

            sleep 0.1
          else
            if (code & 0xff) == codes::READONLY
              raise SQLite3::ReadOnlyException, "#{@data} is read-only (SQLite needs a writable data folder to read a WAL database)"
            end
            raise SQLite3::Exception, "copying #{source.basename} failed (SQLite result #{code})"
          end
        end
      end

      # The stored files not yet copied (skip: paths already in the backup).
      def copy_files(target, skip: [])
        refuse_restored
        root = @data.join(FILES)
        return [] unless root.directory?

        root.glob("**/*").select(&:file?).sort.filter_map do |file|
          relative = file.relative_path_from(@data).to_s
          next if skip.include?(relative)

          destination = target.join(relative)
          FileUtils.mkdir_p(destination.dirname, mode: 0o700)
          FileUtils.cp(file, destination, preserve: true)
          @progress&.call
          entry(destination, target)
        rescue Errno::ENOENT
          refuse_restored
          nil # deleted while copying: the database copied before it no longer names it
        end
      end

      def copy_plain(file, target)
        destination = target.join(file.basename)
        FileUtils.cp(file, destination, preserve: true)
        entry(destination, target)
      end

      # Every file in a backup is the owner's alone (0600), as is its folder
      # and every folder in it (0700): it holds the whole workspace and its key.
      def entry(file, target)
        File.chmod(0o600, file)
        { "path" => file.relative_path_from(target).to_s, "size" => file.size, "sha256" => Digest::SHA256.file(file).hexdigest }
      end

      def write_manifest(target, entries)
        manifest = { "datum" => Datum::VERSION, "made_at" => Time.now.utc.iso8601, "from" => @data.to_s, "files" => entries }
        target.join(MANIFEST).write(JSON.pretty_generate(manifest) + "\n")
        File.chmod(0o600, target.join(MANIFEST))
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

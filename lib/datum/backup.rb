require "digest"
require "fileutils"
require "json"
require "time"
require "tmpdir"
require "rubygems/package"
require "sqlite3"
require_relative "version"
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
  # the first pass). Returns the exit status.
  class Backup
    MANIFEST = "manifest.json".freeze
    DATABASES = "*.sqlite3".freeze
    FILES = "files".freeze
    SECRET = "secret_key_base".freeze

    USAGE = "Usage: bin/datum backup <folder> (a new or empty folder), or bin/datum backup - (a tar archive on standard output)".freeze

    # progress: called after each database and file copied, so a long
    # backup made in the app shows it is alive (WorkspaceExport, #54).
    def initialize(argv, data: Datum.data_path, stdout: $stdout, stderr: $stderr, progress: nil)
      @argv, @data, @stdout, @stderr, @progress = argv, Pathname.new(data), stdout, stderr, progress
    end

    def run
      return usage unless @argv.size == 1
      return stream if @argv.first == "-"

      write_to(Pathname.new(@argv.first).expand_path, report: @stdout)
    end

    private
      # The backup as a tar archive on standard output (bin/datum backup -):
      # written to a folder of its own first, then sent, then removed. Docker
      # uses it: the file is made by the shell that runs the command, so it
      # belongs to that user, whatever user datum runs as in the container.
      # Written by RubyGems' own tar code, not a tar program: the same archive
      # everywhere, with no extended attributes (macOS's tar adds some that
      # its own tar then cannot restore). Folders are 0700, files 0600.
      def stream
        Dir.mktmpdir("datum-backup") do |stage|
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
        0
      end

      def write_to(target, report:)
        return fail("#{target} is not empty. Back up into a new or empty folder") if target.exist? && !target.empty?
        return fail("there is no datum data in #{@data}") unless @data.directory? && databases.any?

        FileUtils.mkdir_p(target, mode: 0o700)
        File.chmod(0o700, target)
        entries = databases.map { copy_database(it, target) }
        entries += copy_files(target)
        entries += copy_files(target, skip: entries.map { it["path"] })
        entries << copy_plain(@data.join(SECRET), target) if @data.join(SECRET).file?
        write_manifest(target, entries)
        report.puts "Backed up #{databases.size} databases and #{entries.count { it["path"].start_with?("#{FILES}/") }} files#{" to #{target}" unless report == @stderr}."
        0
      rescue SystemCallError, SQLite3::Exception => error
        fail("the backup could not be written: #{error.message}")
      end

      def databases = @databases ||= @data.glob(DATABASES).select(&:file?).sort

      def copy_database(source, target)
        destination = target.join(source.basename)
        from = SQLite3::Database.new(source.to_s)
        from.busy_timeout = 5_000
        to = SQLite3::Database.new(destination.to_s)
        backup = SQLite3::Backup.new(to, "main", from, "main")
        nil until backup.step(-1) == SQLite3::Constants::ErrorCode::DONE
        backup.finish
        to.close
        from.close
        @progress&.call
        entry(destination, target)
      end

      # The stored files not yet copied (skip: paths already in the backup).
      def copy_files(target, skip: [])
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

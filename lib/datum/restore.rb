require "digest"
require "fileutils"
require "json"
require "optparse"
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
  # is given, which deletes what is there first. Then
  # it runs the migrations (bin/rails db:prepare), so a backup from an older
  # version of datum is brought up to this one. Stop the app before restoring.
  # Returns the exit status.
  class Restore
    STAGING = "restore-staging".freeze
    USAGE = "Usage: bin/datum restore <backup folder, or - for a tar archive on standard input> [--replace] " \
            "(--replace deletes the data already in DATUM_DATA first)".freeze

    def initialize(argv, data: Datum.data_path, stdin: $stdin, stdout: $stdout, stderr: $stderr, migrate: nil, environment: nil)
      @argv, @data, @stdin, @stdout, @stderr = argv.dup, Pathname.new(data), stdin, stdout, stderr
      @environment = environment || (ENV["RAILS_ENV"].to_s.empty? ? "development" : ENV["RAILS_ENV"])
      @migrate = migrate || -> { system({ "DATUM_DATA" => @data.to_s }, File.expand_path("../../bin/rails", __dir__), "db:prepare", out: File::NULL) }
    end

    def run
      replace = false
      OptionParser.new { it.on("--replace") { replace = true } }.parse!(@argv)
      return usage unless @argv.size == 1
      return from_archive(replace) if @argv.first == "-"

      restore(Pathname.new(@argv.first).expand_path, replace)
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
      def from_archive(replace)
        existed = @data.exist?
        Dir.mktmpdir("datum-restore", staging) do |root|
          archive = File.join(root, "archive.tar")
          @stdin.binmode if @stdin.respond_to?(:binmode)
          File.open(archive, "wb", 0o600) { IO.copy_stream(@stdin, it) }
          stage = File.join(root, "backup")
          Dir.mkdir(stage, 0o700)
          File.open(archive, "rb") { |file| unpack(file, stage) or return fail(NOT_AN_ARCHIVE) }
          return fail(NOT_AN_ARCHIVE) unless File.file?(File.join(stage, Backup::MANIFEST))

          restore(Pathname.new(stage), replace)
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

      def restore(source, replace)
        manifest = read_manifest(source) or return 1
        problem = check(source, manifest) and return fail(problem)
        if holds_data?
          return fail("#{@data} already holds data. Restore into an empty DATUM_DATA, or add --replace to delete what is there first") unless replace

          @data.children.each { FileUtils.rm_rf(it) unless it.basename.to_s == STAGING }
        end
        copy(source, manifest)
        return fail("the files are back, but the migrations did not run. Run bin/rails db:prepare to see why") unless @migrate.call

        @stdout.puts "Restored the backup made by datum #{manifest["datum"]} on #{manifest["made_at"]} into #{@data}."
        0
      rescue SystemCallError => error
        fail("the backup could not be restored: #{error.message}")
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

      def copy(source, manifest)
        FileUtils.mkdir_p(@data)
        manifest["files"].each do |entry|
          destination = @data.join(entry["path"])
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

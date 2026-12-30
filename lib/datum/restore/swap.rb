require "fileutils"
require "json"
require "pathname"
require "securerandom"

module Datum
  class Restore
    STAGING = "restore-staging".freeze
    LOST_AND_FOUND = "lost+found".freeze # a disk's own folder, not ours to move

    # Puts what a restore copied in beside the data (incoming) in the data's
    # place, and what was there aside (replaced). Every move is a rename on one
    # disk. Before the first, the names to move are written to a file (RECORD)
    # in the staging folder, removed after the last, so a swap that was stopped
    # part way is known by its record, whatever else lies in those folders.
    # While there is one, datum does not start (Swap.refuse_unfinished, asked
    # as Rails loads) and is not backed up; `bin/datum restore --undo` moves
    # everything back. Plain Ruby: it runs before the gems are loaded.
    class Swap
      # A record that cannot be followed. The message is a sentence for the operator.
      class Broken < StandardError
        def initialize(problem, advice = "Keep the whole data folder, and restore your backup into a new, empty data folder")
          super("#{problem}. Nothing was changed. #{advice}")
        end
      end

      # Files a Mac puts beside others, which mean nothing here.
      MACS = /\A(\._|\.DS_Store\z)/

      # What lies in a folder, by name, in the encoding the record is written in.
      def self.names(folder) = folder.children.map { it.basename.to_s.dup.force_encoding(Encoding::UTF_8) }

      RECORD = "swap.json".freeze
      UNFINISHED = "a restore was stopped before it finished, and the data folder holds only part of the data. " \
                   "Run bin/datum restore --undo to put back the data from before it, then restore again".freeze

      # Whether data holds a swap that was stopped part way.
      def self.unfinished?(data) = Pathname.new(data).join(STAGING, RECORD).file?

      def self.refuse_unfinished(data)
        abort "datum: #{UNFINISHED}." if unfinished?(data)
      end

      # Random, and new each time a restore or an undo has moved the data: a
      # backup compares it at its start and its end. It is put in the data
      # folder after the last move and before the record goes, so whoever looks
      # for the record first and reads this second misses neither. It belongs to
      # the folder: not moved, not backed up. nil where nothing was ever restored.
      MARK = ".last-restore".freeze

      def self.mark(data)
        Pathname.new(data).join(MARK).read
      rescue Errno::ENOENT
        nil
      end

      # Says so when something else is where the mark goes, before a restore or
      # an undo moves anything.
      def self.refuse_no_mark(data)
        path = Pathname.new(data).join(MARK)
        return if path.lstat.file?

        raise Broken.new("#{path} is not a file, and datum keeps a note of the last restore there", "Move it away, then try again")
      rescue Errno::ENOENT
        nil
      end

      # The file a restore keeps locked while it runs (Lock).
      LOCK = ".restore-lock".freeze

      # What lies in the data folder that is not the data.
      NOT_DATA = [ STAGING, LOST_AND_FOUND, MARK, LOCK, "backup-staging" ].freeze

      # A Mac's own order to the drive to write out what it still holds in its
      # memory, from <sys/fcntl.h>; Ruby has no name for it. Its fsync does not
      # ask the drive for that.
      FULL_FLUSH = 51 if RUBY_PLATFORM.include?("darwin")

      # What a disk that does not know that order answers: it is not supported
      # (a network disk), not valid there, or not one for this kind of file (a
      # disk run by a program of its own). Any other answer is an error.
      REFUSED = [ Errno::ENOTSUP, Errno::EOPNOTSUPP, Errno::EINVAL, Errno::ENOTTY ].freeze

      WINDOWS = RUBY_PLATFORM.match?(/mswin|mingw/)

      # Has an open file, or folder, on the disk itself. A disk that does not
      # take a Mac's order gets the plain one.
      def self.sync(file)
        return file.fsync unless const_defined?(:FULL_FLUSH, false)

        begin
          file.fcntl(FULL_FLUSH)
        rescue *REFUSED
          file.fsync
        end
      end

      # Has what was written to a file, or the names in a folder, on the disk
      # itself, so it is there after a power cut.
      def self.flush(path)
        return flush_on_windows(path) if WINDOWS && File.file?(path)

        File.open(path) { sync(it) }
      rescue Errno::EACCES, Errno::EINVAL, Errno::EISDIR, Errno::EBADF, Errno::ENOTSUP
        raise unless File.directory?(path) # not every system flushes a folder (Windows)
      end

      # Windows flushes only a file open for writing, which one marked
      # read-only is not: the mark is taken off for as long as that takes.
      def self.flush_on_windows(path)
        mode = File.stat(path).mode
        marked = !File.writable?(path)
        File.chmod(mode | 0o200, path) if marked
        File.open(path, "r+") { sync(it) }
      ensure
        File.chmod(mode, path) if marked
      end
      private_class_method :flush_on_windows

      # The same for a folder, all in it and each folder below it.
      def self.flush_all(folder)
        folder.find { flush(it) unless it.symlink? }
      end

      # What a restore that is over left in the staging folder, in a sentence,
      # or nil. It is only said, never deleted: it may be somebody's only copy.
      def self.leftovers(data)
        staging = Pathname.new(data).join(STAGING)
        return if unfinished?(data) || !staging.directory?

        left = names(staging).map(&:scrub).grep_v(MACS).sort
        return if left.empty?

        "#{staging} holds what an earlier restore left (#{left.join(", ")}). datum does not use it, and it takes up space. " \
          "If no restore is running and you need nothing in it, delete that folder"
      rescue SystemCallError
        nil
      end

      # The unfinished swap in data, from its record. What the record names is
      # moved and deleted, so all of it is checked before anything is: Broken
      # unless it names two of the restore's own folders and plain names.
      def self.unfinished(data)
        data = Pathname.new(data)
        staging = data.join(STAGING)
        record = JSON.parse(staging.join(RECORD).read)
        folders = %w[incoming replaced].map { |kind| own_folder(staging, kind, record[kind]) } if record.is_a?(Hash)
        lists = record.values_at("leaving", "arriving") if folders&.all?
        unless lists&.all? { |list| list.is_a?(Array) && list.all? { plain?(it) && ![ STAGING, LOST_AND_FOUND ].include?(it.downcase) } }
          raise Broken, "#{staging.join(RECORD)}, the list of what was moved, is damaged"
        end
        unlisted = names(folders.last).grep_v(MACS) - lists.first
        raise Broken, "#{staging.join(RECORD)}, the list of what was moved, does not name #{unlisted.first.inspect}, which was" if unlisted.any?
        noted = record["databases"]
        unless noted.is_a?(Hash) && noted.keys.sort == lists.first.grep(DATABASE).sort && noted.values.all? { |state| state.is_a?(Array) && state.size == 2 && state.all?(Integer) }
          raise Broken, "#{staging.join(RECORD)}, the list of what was moved, is damaged"
        end

        new(data, *folders, *lists, databases: noted)
      rescue JSON::ParserError, EncodingError
        raise Broken, "#{staging.join(RECORD)}, the list of what was moved, is damaged"
      end

      # The name of one thing in a folder, never a path to somewhere else.
      def self.plain?(name)
        name.is_a?(String) && name.valid_encoding? && !name.empty? && ![ ".", ".." ].include?(name) && !name.match?(%r{[/\0]})
      end

      def self.own_folder(staging, kind, name)
        return unless plain?(name) && name.start_with?(kind)

        folder = staging.join(name)
        folder if folder.directory? && !folder.symlink? && !staging.symlink?
      end
      private_class_method :plain?, :own_folder

      # unsure: the error when all is where it goes but the disk did not say
      # that the record is gone. After a power cut it may be back, and undo
      # needs both folders then, so the caller deletes nothing.
      attr_reader :incoming, :replaced, :unsure

      # An old database, or the log SQLite keeps beside one: the two only fit together.
      LOG = /-(wal|journal)\z/
      DATABASE = /\.sqlite3(-wal|-journal)?\z/

      # leaving and arriving: the names moved out of data, and into it.
      # databases: the size and time of each old database and its log, by name.
      def initialize(data, incoming, replaced, leaving, arriving, databases: nil)
        @data, @incoming, @replaced, @leaving, @arriving = data, incoming, replaced, leaving, arriving
        @databases = databases
        @record = data.join(STAGING, RECORD)
      end

      # Whatever stops it (an error, an interrupt), the moves made are undone.
      # Each step is on the disk before the next: the copy, the record, the
      # moves, and only then the record goes.
      def run
        File.write(new_mark, SecureRandom.hex(16)) # now, while a full disk stops nothing half way
        self.class.flush_all(@incoming)
        write_record
        @leaving.each { File.rename(@data.join(it), @replaced.join(it)) }
        @arriving.each { File.rename(@incoming.join(it), @data.join(it)) }
        forget
      rescue Exception
        @record.exist? ? undo_at_once : FileUtils.rm_f([ beside, new_mark ])
        raise
      end

      # Moves everything back. Which moves were made is read from where things
      # are, so it can be stopped and run again. What was put in the data
      # folder since (a new upload, the log SQLite keeps beside a database that
      # arrived) is set aside first, before anything old is back beside it. So
      # is the restored copy once any of it had arrived: something may have
      # been saved in it. The block is called when all is back, while the
      # record is still there: stopped before the end of it, undo is run again.
      def undo
        gone = @leaving.find { it.end_with?(".sqlite3") && !there?(@replaced.join(it)) && (arrived?(it) || !there?(@data.join(it))) }
        raise Broken, "#{gone} from before the restore is missing" if gone

        refuse_parted
        self.class.refuse_no_mark(@data)
        self.class.names(@data).each { move(@data, it, added) if since?(it) }
        @arriving.each { move(@data, it, restored) if arrived?(it) && there?(@data.join(it)) }
        @leaving.each { File.rename(@replaced.join(it), @data.join(it)) if there?(@replaced.join(it)) }
        self.class.names(@incoming).each { move(@incoming, it, restored) } if restored.directory?
        yield if block_given?
        forget
      end

      # Where undo sets things aside: named after incoming, so an undo that is
      # run again uses the same one.
      def aside = @incoming.dirname.join(@incoming.basename.to_s.sub("incoming", "set-aside"))

      # What was set aside and where, in sentences, or nil.
      def aside_notice
        kept = []
        kept << "The restored copy, with anything saved in it since, is in #{restored}." if restored.directory?
        kept << "What else was put in the data folder since is in #{added}: #{self.class.names(added).sort.join(", ")}." if added.directory?
        "#{kept.join(" ")} Delete #{aside} if you do not need it." if kept.any?
      end

      private
        def there?(path) = path.exist? || path.symlink?

        def restored = aside.join("restored")

        def added = aside.join("added")

        def state(path)
          stat = path.exist? ? path.stat : path.lstat
          [ stat.size, stat.mtime.to_i * 1_000_000_000 + stat.mtime.nsec ]
        end

        # A database and its log, one moved and one not: whatever opened the
        # one left behind may have changed it, and then the two do not fit.
        def refuse_parted
          @leaving.grep(LOG).each do |log|
            database = log.sub(LOG, "")
            next unless @databases.key?(database) && there?(@replaced.join(log)) != there?(@replaced.join(database))

            moved, left = there?(@replaced.join(log)) ? [ log, database ] : [ database, log ]
            next if there?(@data.join(left)) && state(@data.join(left)) == @databases[left]

            raise Broken, "#{left} was changed after the restore stopped, so it no longer fits #{moved} from before the restore, which is in #{@replaced}"
          end
        end

        # Undone by the restore itself: nothing was saved in its copy.
        def undo_at_once
          undo
          return if unsure

          FileUtils.rm_rf(restored)
          Dir.rmdir(aside) if aside.directory? && aside.empty?
        end

        # Whether what is in the data folder by that name is the backup's.
        def arrived?(name) = @arriving.include?(name) && !there?(@incoming.join(name)) && !there?(restored.join(name))

        # Whether it is neither the backup's nor what was there before. A log
        # beside an old database that has not moved is that database's own.
        def since?(name)
          return false if NOT_DATA.include?(name) || arrived?(name)
          return there?(@replaced.join(name)) if @leaving.include?(name)
          return true if @arriving.include?(name)
          return false if name == Backup::SECRET

          database = name.sub(/-(wal|shm|journal)\z/, "")
          !@leaving.include?(database) || arrived?(database) || there?(@replaced.join(database))
        end

        def move(from, name, to)
          unless to.directory?
            FileUtils.mkdir_p(to, mode: 0o700)
            [ aside, aside.dirname ].each { self.class.flush(it) } # the new folders' names
          end
          target = to.join(name)
          target = to.join("#{name}.#{(2..).find { !there?(to.join("#{name}.#{it}")) }}") if there?(target)
          File.rename(from.join(name), target)
        end

        # All is where it goes: a new mark first, then the record goes, once
        # all of that is on the disk.
        def forget
          File.write(new_mark, SecureRandom.hex(16)) unless new_mark.exist?
          self.class.flush(new_mark)
          File.rename(new_mark, @data.join(MARK))
          [ @incoming, @replaced, restored, added, aside, @data ].each { self.class.flush(it) if it.directory? }
          File.delete(@record)
          begin
            self.class.flush(@record.dirname)
          rescue SystemCallError => error
            @unsure = error # too late to go back: the data is in place
          end
        end

        def beside = "#{@record}.new"

        # Named so that what clears the restore's own copies takes it too.
        def new_mark = @record.dirname.join("incoming-mark")

        # Whole on the disk before anything moves: written beside, then renamed.
        def write_record
          unwritable = [ *@leaving, *@arriving ].find { !it.valid_encoding? }
          raise Broken.new("the name #{unwritable.inspect} in the data folder is not valid UTF-8", "Rename it, then restore again") if unwritable

          @databases = @leaving.grep(DATABASE).to_h { [ it, state(@data.join(it)) ] }
          File.open(beside, "w", 0o600) do |file|
            file.write(JSON.generate("incoming" => @incoming.basename.to_s, "replaced" => @replaced.basename.to_s, "leaving" => @leaving, "arriving" => @arriving, "databases" => @databases))
            self.class.sync(file)
          end
          # The folders it names, and the staging folder itself, before it.
          [ @record.dirname, @data ].each { self.class.flush(it) }
          File.rename(beside, @record)
          self.class.flush(@record.dirname)
        end
    end
  end
end

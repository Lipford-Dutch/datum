require "fileutils"
require "pathname"
require_relative "swap"
require_relative "../backup"

module Datum
  class Restore
    # One restore, or one undo, at a time in a data folder: a lock on a file in
    # it, held from the start to the end. The system lets go of it when the
    # process ends, however it ends, so nothing is ever left to clear away. The
    # file stays, like Swap::MARK: it belongs to the folder, and is not moved
    # and not backed up. A backup does not take it: it can run beside a
    # restore, and the record and the mark tell it that one moved the data.
    class Lock
      class Taken < StandardError; end

      TRIES = 100

      # Runs the block with the lock held, giving it the locked file, and makes
      # the data folder where there is none; that goes again if nothing was
      # restored into it, and the file goes from a folder with nothing else in
      # it. Taken when another process holds the lock.
      def self.hold(data)
        data = Pathname.new(data)
        made, file = nil
        TRIES.times do
          made ||= !data.exist?
          break if (file = take(data))
        end
        raise Taken unless file

        yield file
      ensure
        if file
          ours = made ? [ Swap::MARK, Swap::LOCK ] : [ Swap::LOCK ]
          empty = (Swap.names(data) - ours).empty?
          ours.each { FileUtils.rm_f(data.join(it)) } if empty # while it is held
          file.close
          remove(data) if empty && made
        end
      end

      # Another restore may be starting in it just now, and then it stays.
      def self.remove(data)
        Dir.rmdir(data)
      rescue SystemCallError
        nil
      end

      # The locked file, or nil when a restore that ended took the file or its
      # folder away meanwhile (macOS may say EINVAL), and there is a new one to
      # lock.
      def self.take(data)
        FileUtils.mkdir_p(data, mode: 0o700)
        path = data.join(Swap::LOCK)
        file = File.open(path, File::CREAT | File::RDWR | Backup::SHARED, 0o600)
        locked = file.flock(File::LOCK_EX | File::LOCK_NB)
        raise Taken unless locked
        return file if File.identical?(path, file)

        file.close
        nil
      rescue Errno::ENOENT, Errno::EINVAL
        file&.close
        nil
      rescue Taken
        file.close
        raise
      end
      private_class_method :take, :remove
    end
  end
end

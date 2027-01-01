require_relative "../../lib/datum/backup"

# The whole workspace as a zip of files (M13), for an owner: made in the
# background (WorkspaceExportJob, Export::Workspace) and downloaded once
# through a one-time link (?token=, only its digest kept) that expires after
# LIFETIME. The link is shown once, when the export is asked for; it opens
# the file once it is ready. It is a way out, not a backup.
#
# #54: kind "backup" is a backup of the whole install instead, the tar that
# `bin/datum backup -` writes (Datum::Backup, safe while datum runs), made
# the same way in the background and downloaded the same way. It is kept in
# TMP, outside the data folder, so it is never stored as a file of the
# workspace nor taken into the next backup. Restore stays a command.
#
# The zip is the whole workspace, so it is kept no longer than needed: it is
# removed once sent (even if the download is cut off), and RemoveOldExportsJob
# removes the files of exports that can no longer be downloaded, ends exports
# whose process stopped, and removes what they left in TMP.
class WorkspaceExport < ApplicationRecord
  include OneTimeLink

  LIFETIME = 24.hours
  STATES = %w[queued running done failed].freeze
  KINDS = %w[files backup].freeze
  CHUNK = 64.kilobytes # a backup is sent this much at a time
  # An export with no progress this long was lost with its process.
  STALE = 10.minutes
  # A used link's file stays this long before clean-up removes it, so a
  # clean-up running between marking the link used and opening the file does
  # not break the download. The download itself removes the file when it ends.
  DOWNLOAD_GRACE = 5.minutes
  # Where a zip is written before it is kept. The desktop app may not write in
  # its own folder (config/puma.rb), so there it is the app's folder for
  # temporary files.
  TMP = (ENV["DATUM_DESKTOP"] ? Pathname(Dir.tmpdir) : Rails.root.join("tmp")).join("exports")
  # Where the desktop app kept them up to 0.6.0.
  OLD_TMP = Rails.root.join("tmp", "exports")

  belongs_to :member
  has_one_attached :archive

  validates :state, inclusion: { in: STATES }
  validates :kind, inclusion: { in: KINDS }

  # Starts an export (kind "files") or a backup (kind "backup") for an owner
  # who is a person (an agent never exports the whole workspace, whatever
  # its role).
  def self.start(member, kind: "files")
    raise Access::Denied, "Only owners export the workspace" unless member&.owner? && !member.agent?

    create!(member: member, kind: kind).tap { |export| WorkspaceExportJob.perform_later(export) }
  end

  # The recurring clean up: files of exports used (past DOWNLOAD_GRACE),
  # expired, revoked or failed; exports whose process stopped; zips left half
  # written.
  def self.remove_old
    where(state: %w[queued running]).where(updated_at: ...STALE.ago).find_each(&:stopped)
    keep = usable.or(where(used_at: DOWNLOAD_GRACE.ago..))
    where.not(id: keep.select(:id)).or(where(state: "failed")).find_each(&:remove_file)
    # A file being written changes as it grows; one untouched this long was left.
    Dir.glob(TMP.join("*.{zip,part}")).each { |path| delete_if_there(path) { File.mtime(path) < STALE.ago } }
    remove_earlier_folder
  end

  # Deletes path (when the block says so). An export that ends, a download or
  # another clean up may have removed it meanwhile: then there is nothing to do.
  def self.delete_if_there(path)
    File.delete(path) if !block_given? || yield
  rescue Errno::ENOENT
    nil
  end

  # Removes the folder the desktop app used before, unless it is the one in
  # use, or one of them is inside the other, however the two are written (a
  # link, other capitals).
  def self.remove_earlier_folder
    return unless OLD_TMP.exist?

    FileUtils.rm_rf(OLD_TMP) unless within?(TMP, OLD_TMP) || within?(OLD_TMP, TMP)
  end

  # Whether path is folder or lies in it. path may not be made yet: then its
  # nearest parent that is there decides. A path that leads nowhere, in a
  # circle or where datum may not look could be anywhere: true, and the
  # folder stays.
  def self.within?(path, folder)
    path.ascend.find { made?(it) }.realpath.ascend.any? { File.identical?(it, folder) }
  rescue SystemCallError
    true
  end

  # A link is there wherever it leads.
  def self.made?(path)
    path.lstat
    true
  rescue Errno::ENOENT
    false
  end
  private_class_method :remove_earlier_folder, :within?, :made?

  def backup? = kind == "backup"

  def ready? = state == "done" && (backup? ? backup_path.file? : archive.attached?)

  # Writes the zip and keeps it. Its file in TMP is removed whatever happens.
  # A backup is written in TMP and kept there. TMP and everything in it is
  # only this user's to read: each file is the whole workspace.
  def build
    update!(state: "running")
    FileUtils.mkdir_p(TMP, mode: 0o700)
    File.chmod(0o700, TMP) # made by an earlier version, perhaps
    return build_backup if backup?

    path = TMP.join("export-#{id}-#{Process.pid}-#{SecureRandom.hex(8)}.zip")
    File.open(path, "wb", 0o600) { } # made private before anything is in it
    Export::Workspace.new(member).write(path, progress: -> { touch if updated_at < 30.seconds.ago })
    File.open(path, "rb") do |file|
      archive.attach(io: file, filename: "datum workspace #{created_at.utc.strftime("%Y-%m-%d %H%M")}.zip", content_type: "application/zip")
    end
    update!(state: "done")
  rescue StandardError => error
    Rails.logger.error("Workspace export #{id} failed: #{error.class}: #{error.message}")
    update!(state: "failed", message: "The export could not be made. Try again.")
  ensure
    self.class.delete_if_there(path) if path
  end

  # An export whose process ended before it finished.
  def stopped
    update!(state: "failed", message: "The #{backup? ? "backup" : "export"} stopped before it finished. Make a new one.")
    remove_file
  end

  # Marks the link used. Raises OneTimeLink::Unusable for a link used,
  # expired or revoked.
  def download!
    transaction { claim! }
  end

  # Yields the file a chunk at a time, then removes it: once sent, or once
  # the download is cut off.
  def stream(&)
    if backup?
      backup_path.open("rb") { |file| yield file.read(CHUNK) until file.eof? }
    else
      archive.blob.download(&)
    end
  ensure
    remove_file
  end

  def filename = backup? ? "datum backup #{created_at.utc.strftime("%Y-%m-%d %H%M")}.tar" : archive.filename.to_s
  def content_type = backup? ? "application/x-tar" : "application/zip"
  def byte_size = backup? ? backup_path.size : archive.blob.byte_size

  def remove_file
    if backup?
      FileUtils.rm_f(backup_path)
    elsif archive.attached?
      archive.purge
    end
  end

  private
    # Where a finished backup waits for its download.
    # Named by its link's digest as well as its id, so it is never another
    # database's export of the same id (test processes share TMP).
    def backup_path = TMP.join("backup-#{id}-#{token_digest.first(16)}.tar")

    # The same tar as `bin/datum backup -`, written beside its final name
    # and moved there when whole, so a half-written one is never sent.
    def build_backup
      part = TMP.join("backup-#{id}-#{SecureRandom.hex(8)}.part")
      errors = StringIO.new
      status = File.open(part, "wb", 0o600) do |file|
        Datum::Backup.new([ "-" ], stdout: file, stderr: errors, progress: -> { touch if updated_at < 30.seconds.ago }).run
      end
      raise "bin/datum backup failed: #{errors.string.strip}" unless status.zero?

      File.rename(part, backup_path)
      update!(state: "done")
    rescue StandardError => error
      Rails.logger.error("Backup #{id} failed: #{error.class}: #{error.message}")
      update!(state: "failed", message: "The backup could not be made. Try again.")
    ensure
      FileUtils.rm_f(part) if part
    end
end

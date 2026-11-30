# The whole workspace as a zip of files (M13), for an owner: made in the
# background (WorkspaceExportJob, Export::Workspace) and downloaded once
# through a one-time link (?token=, only its digest kept) that expires after
# LIFETIME. The link is shown once, when the export is asked for; it opens
# the file once it is ready. It is a way out, not a backup (M15 has backup
# and restore).
#
# The zip is the whole workspace, so it is kept no longer than needed: it is
# removed once sent (even if the download is cut off), and RemoveOldExportsJob
# removes the files of exports that can no longer be downloaded, ends exports
# whose process stopped, and removes what they left in TMP.
class WorkspaceExport < ApplicationRecord
  include OneTimeLink

  LIFETIME = 24.hours
  STATES = %w[queued running done failed].freeze
  # An export with no progress this long was lost with its process.
  STALE = 10.minutes
  # Where a zip is written before it is kept.
  TMP = Rails.root.join("tmp", "exports")

  belongs_to :member
  has_one_attached :archive

  validates :state, inclusion: { in: STATES }

  # Starts an export for an owner who is a person (an agent never exports
  # the whole workspace, whatever its role).
  def self.start(member)
    raise Access::Denied, "Only owners export the workspace" unless member&.owner? && !member.agent?

    create!(member: member).tap { |export| WorkspaceExportJob.perform_later(export) }
  end

  # The recurring clean up: files of exports used, expired, revoked or
  # failed; exports whose process stopped; zips left half written.
  def self.remove_old
    where(state: %w[queued running]).where(updated_at: ...STALE.ago).find_each(&:stopped)
    where.not(id: usable.select(:id)).or(where(state: "failed")).find_each { it.archive.purge if it.archive.attached? }
    # A zip being written changes as it grows; one untouched this long was left.
    Dir.glob(TMP.join("*.zip")).each { |path| File.delete(path) if File.mtime(path) < STALE.ago }
  end

  def ready? = state == "done" && archive.attached?

  # Writes the zip and keeps it. Its file in TMP is removed whatever happens.
  def build
    update!(state: "running")
    FileUtils.mkdir_p(TMP)
    path = TMP.join("export-#{id}-#{Process.pid}-#{SecureRandom.hex(8)}.zip")
    Export::Workspace.new(member).write(path, progress: -> { touch if updated_at < 30.seconds.ago })
    File.open(path, "rb") do |file|
      archive.attach(io: file, filename: "datum workspace #{created_at.utc.strftime("%Y-%m-%d %H%M")}.zip", content_type: "application/zip")
    end
    update!(state: "done")
  rescue StandardError => error
    Rails.logger.error("Workspace export #{id} failed: #{error.class}: #{error.message}")
    update!(state: "failed", message: "The export could not be made. Try again.")
  ensure
    File.delete(path) if path && File.exist?(path)
  end

  # An export whose process ended before it finished.
  def stopped
    update!(state: "failed", message: "The export stopped before it finished. Make a new one.")
    archive.purge if archive.attached?
  end

  # Marks the link used and answers the archive to send. Raises
  # OneTimeLink::Unusable for a link used, expired or revoked.
  def download!
    transaction { claim! }
    archive.blob
  end

  # Yields the zip a chunk at a time, then removes it: once sent, or once the
  # download is cut off.
  def stream(&)
    archive.blob.download(&)
  ensure
    archive.purge if archive.attached?
  end

  def filename = archive.filename.to_s
end

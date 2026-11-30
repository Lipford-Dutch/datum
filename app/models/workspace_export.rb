# The whole workspace as a zip of files (M13), for an owner: made in the
# background (WorkspaceExportJob, Export::Workspace) and downloaded once
# through a one-time link (?token=, only its digest kept) that expires after
# LIFETIME. The link is shown once, when the export is asked for; it opens
# the file once it is ready. It is a way out, not a backup (M15 has backup
# and restore).
class WorkspaceExport < ApplicationRecord
  include OneTimeLink

  LIFETIME = 24.hours
  STATES = %w[queued running done failed].freeze

  belongs_to :member
  has_one_attached :archive

  validates :state, inclusion: { in: STATES }

  # Starts an export for an owner. Older exports that can no longer be
  # downloaded give up their files.
  def self.start(member)
    raise Access::Denied, "Only owners export the workspace" unless member&.owner?

    where.not(id: usable.select(:id)).find_each { it.archive.purge_later if it.archive.attached? }
    create!(member: member).tap { |export| WorkspaceExportJob.perform_later(export) }
  end

  def ready? = state == "done" && archive.attached?

  # Writes the zip and keeps it.
  def build
    update!(state: "running")
    Tempfile.create([ "datum-export", ".zip" ]) do |file|
      Export::Workspace.new(member).write(file.path)
      archive.attach(io: File.open(file.path), filename: "datum workspace #{created_at.utc.strftime("%Y-%m-%d %H%M")}.zip", content_type: "application/zip")
    end
    update!(state: "done")
  rescue StandardError => error
    Rails.logger.error("Workspace export #{id} failed: #{error.class}: #{error.message}")
    update!(state: "failed", message: "The export could not be made. Try again.")
  end

  # Marks the link used and answers the archive to send. Raises
  # OneTimeLink::Unusable for a link used, expired or revoked.
  def download!
    transaction { claim! }
    archive.blob
  end

  def filename = archive.filename.to_s
end

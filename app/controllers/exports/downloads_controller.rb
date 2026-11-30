# Downloading a workspace export through its one-time link (?token=), for a
# signed-in owner. Until the file is ready the link says so and is not used
# up; once it is, the first download uses it and the file is removed after.
class Exports::DownloadsController < ApplicationController
  require_role :owner
  before_action :set_export
  rescue_from OneTimeLink::Unusable, with: :render_unusable

  def show
    return render(:waiting) unless @export.ready?

    blob = @export.download!
    headers["Content-Type"] = "application/zip"
    headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: @export.filename)
    headers["Content-Length"] = blob.byte_size.to_s
    headers["Cache-Control"] = "no-store"
    export = @export
    self.response_body = Enumerator.new do |chunks|
      blob.download { chunks << it }
      export.archive.purge_later
    end
  end

  private
    def set_export
      @export = WorkspaceExport.find_by_token(params[:token])
      render_unusable unless @export&.usable? && @export.state != "failed"
    end

    def render_unusable
      render :unusable, status: :gone
    end
end

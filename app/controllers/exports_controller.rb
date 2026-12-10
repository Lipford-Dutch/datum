# The whole workspace as files (M13), or a backup of it (#54), for owners:
# start one, and see the recent ones. The download link is shown once, when
# it is made.
class ExportsController < ApplicationController
  require_role :owner

  def index
    @exports = WorkspaceExport.where(member: Current.member).order(id: :desc).limit(10)
  end

  def create
    backup = params[:kind] == "backup"
    export = WorkspaceExport.start(Current.member, kind: backup ? "backup" : "files")
    redirect_to exports_path, flash: { link: export_download_url(token: export.token), link_download: true,
      link_label: "The download link for this #{backup ? "backup" : "export"}. It works once, within 24 hours, as soon as the file is ready." }
  end
end

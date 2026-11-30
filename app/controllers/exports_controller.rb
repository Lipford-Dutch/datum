# The whole workspace as files (M13), for owners: start an export, and see
# the recent ones. The download link is shown once, when it is made.
class ExportsController < ApplicationController
  require_role :owner

  def index
    @exports = WorkspaceExport.where(member: Current.member).order(id: :desc).limit(10)
  end

  def create
    export = WorkspaceExport.start(Current.member)
    redirect_to exports_path, flash: { link: export_download_url(token: export.token),
      link_label: "The download link for this export. It works once, within 24 hours, as soon as the file is ready." }
  end
end

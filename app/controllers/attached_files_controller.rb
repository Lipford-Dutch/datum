# A file by the signed id its attachment tag carries, for the editor: a tag
# copied from this workspace under an earlier address still finds its file.
# Only for whoever may see the file, as at the file's own address, where this
# goes (FileAccess).
class AttachedFilesController < ApplicationController
  def show
    found = AttachmentTags.resolve(params[:sgid])
    blob = found if found.is_a?(ActiveStorage::Blob)
    raise ActiveRecord::RecordNotFound unless Access.new(Current.member).allow_file?(blob)

    redirect_to AttachmentTags.address(blob, preview: params[:preview].present?)
  end

  private
    # Signed out: to sign in, without coming back to a bare file afterwards (as
    # FileAccess), and still to the page that was asked for before it.
    def request_authentication = redirect_to(new_session_path)
end

# A file by the signed id its attachment tag carries, for the editor: a tag
# copied from this workspace under an earlier address still finds its file.
# Only for whoever may see the file, as at the file's own address, where this
# goes (FileAccess). As JSON it only answers whether this member could save the
# file in a page: 204, or 404 (outside_files.js asks when one is pasted).
class AttachedFilesController < ApplicationController
  def show
    blob = AttachmentTags.resolve(params[:sgid])
    raise ActiveRecord::RecordNotFound unless blob.is_a?(ActiveStorage::Blob)
    return head(Page::Body::Attachments.usable?(blob, Current.member, Current.session) ? :no_content : :not_found) if request.format.json?
    raise ActiveRecord::RecordNotFound unless Access.new(Current.member).allow_file?(blob)

    redirect_to AttachmentTags.address(blob, preview: params[:preview].present?)
  end

  private
    # Signed out: to sign in, without coming back to a bare file afterwards (FileAccess).
    def request_authentication
      super
      session.delete(:return_to_after_authenticating)
    end
end

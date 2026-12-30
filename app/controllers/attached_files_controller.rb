# A file by the signed id its attachment tag carries, for the editor: a tag
# copied from this workspace under an earlier address still finds its file.
# Only for whoever may see the file, as at the file's own address, where this
# goes (FileAccess).
class AttachedFilesController < ApplicationController
  def show
    blob = AttachmentTags.resolve(params[:sgid])
    raise ActiveRecord::RecordNotFound unless blob.is_a?(ActiveStorage::Blob) && Access.new(Current.member).allow_file?(blob)

    redirect_to AttachmentTags.address(blob, preview: params[:preview].present?)
  end
end

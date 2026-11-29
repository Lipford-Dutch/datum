# A file under a public link: held by a page the link reaches (a body, or a
# row's attachment field), streamed through the app. The signed id alone is
# never enough: the link must be on and reach a page that holds the file.
class Public::FilesController < Public::BaseController
  include ActiveStorage::Streaming

  def show
    blob = ActiveStorage::Blob.find_signed(params[:id])
    raise ActiveRecord::RecordNotFound unless access.allow_file?(blob)

    send_blob_stream blob, disposition: params[:disposition]
  end
end

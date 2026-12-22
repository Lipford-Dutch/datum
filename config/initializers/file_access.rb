# Active Storage's controllers serve files to anyone holding a signed URL.
# FileAccess makes each of them require a member who may view the page the
# file belongs to (app/controllers/concerns/file_access.rb), and marks each
# direct upload with the session it came from.
Rails.application.config.to_prepare do
  [
    ActiveStorage::Blobs::RedirectController, ActiveStorage::Blobs::ProxyController,
    ActiveStorage::Representations::RedirectController, ActiveStorage::Representations::ProxyController,
    ActiveStorage::DiskController, ActiveStorage::DirectUploadsController
  ].each { it.include(FileAccess) }
  ActiveStorage::DirectUploadsController.prepend(FileAccess::Uploads)
  # #136: a preview asked for where none can be made is not there (404).
  [ ActiveStorage::Representations::RedirectController, ActiveStorage::Representations::ProxyController ].each do
    it.before_action { raise ActiveRecord::RecordNotFound, "no image processor" unless Datum.previews? }
  end
end

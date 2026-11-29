# Stored files (images and attachments in page bodies) are served only to a
# signed-in member who may view a page that holds them, and only a member
# who may add pages can upload. Included into Active Storage's own
# controllers (config/initializers/file_access.rb), so a direct URL to a file
# does not work signed out or for a page the member may not see. Runs before
# Active Storage looks up or processes anything.
module FileAccess
  extend ActiveSupport::Concern
  include Authentication

  included do
    prepend_before_action :require_file_access
    prepend_before_action :require_authentication
  end

  private
    # Signed out: to sign in, without coming back to a bare file afterwards.
    def request_authentication
      redirect_to Rails.application.routes.url_helpers.new_session_path
    end

    def require_file_access
      head :not_found unless file_allowed?
    end

    def file_allowed?
      access = Access.new(Current.member)
      case self
      when ActiveStorage::DirectUploadsController then access.allow?(:edit, nil)
      when ActiveStorage::DiskController
        action_name == "update" ? access.allow?(:edit, nil) : viewable?(access, disk_blob)
      else viewable?(access, ActiveStorage::Blob.find_signed(params[:signed_blob_id] || params[:signed_id]))
      end
    end

    # A file in a page body, or in a row's attachment field, may be seen by
    # whoever may view that page. One not yet saved anywhere (just uploaded)
    # only by a member who can upload.
    # A resized image is a blob of its own, held by a variant record of the original.
    def viewable?(access, blob)
      return false unless blob

      records = blob.attachments.map(&:record)
      records = records.flat_map { it.is_a?(ActiveStorage::VariantRecord) ? it.blob.attachments.map(&:record) : it }
      return access.allow?(:edit, nil) if records.empty?

      records.any? do |record|
        page = record.is_a?(ActionText::RichText) ? record.record : record
        page.is_a?(Page) && access.allow?(:view, page)
      end
    end

    # The blob behind a disk URL; a variant's key starts "variants/<blob key>/".
    def disk_blob
      key = ActiveStorage.verifier.verified(params[:encoded_key], purpose: :blob_key)&.deep_symbolize_keys&.dig(:key).to_s
      key = key.split("/")[1].to_s if key.start_with?("variants/")
      ActiveStorage::Blob.find_by(key: key) if key.present?
    end
end

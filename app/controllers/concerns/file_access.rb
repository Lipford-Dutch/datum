# Stored files (images and attachments in page bodies) are served only to a
# signed-in member who may view a page that holds them, and only a member
# who may add pages can upload; Access#allow_file? decides. Included into
# Active Storage's own controllers (config/initializers/file_access.rb), so a
# direct URL to a file does not work signed out or for a page the member may
# not see. Runs before Active Storage looks up or processes anything. Files
# under a public link are served through the link (Shared::FilesController).
module FileAccess
  extend ActiveSupport::Concern
  include Authentication

  included do
    prepend_before_action :require_file_access
    prepend_before_action :require_authentication
  end

  # Prepended to Active Storage's direct uploads: a file over the limit
  # (Datum.max_upload_bytes) is refused by the size it says it has, the only
  # size its upload then takes. Each upload is marked with
  # the session it came from, whatever the browser sent, so a body saved in
  # that session may use it before any page holds it (Page::Body).
  module Uploads
    def create
      size = params.dig(:blob, :byte_size).to_s
      return super if size.match?(/\A\d+\z/) && size.to_i <= Datum.max_upload_bytes

      sentence = size.match?(/\A\d+\z/) ? Datum.upload_too_large : "A file needs its size."
      render json: { error: sentence, errors: [ sentence ] }, status: :unprocessable_entity
    end

    private
      def blob_args
        args = super
        args.merge(metadata: (args[:metadata] || {}).to_h.merge(Page::Body::UPLOADED_IN => Current.session&.id))
      end
  end

  private
    # Never kept by a browser or a proxy: require_authentication asks for this,
    # and Active Storage's own caching (its proxies mark a file public for 100
    # years) must not undo it, or a copy would outlive the member's access.
    def no_store
      response.cache_control.replace(private: true, no_store: true)
    end

    def http_cache_forever(public: false) = yield

    def expires_in(*) = no_store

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
        action_name == "update" ? access.allow?(:edit, nil) : access.allow_file?(disk_blob)
      else access.allow_file?(ActiveStorage::Blob.find_signed(params[:signed_blob_id] || params[:signed_id]))
      end
    end

    # The blob behind a disk URL; a variant's key starts "variants/<blob key>/".
    def disk_blob
      key = ActiveStorage.verifier.verified(params[:encoded_key], purpose: :blob_key)&.deep_symbolize_keys&.dig(:key).to_s
      key = key.split("/")[1].to_s if key.start_with?("variants/")
      ActiveStorage::Blob.find_by(key: key) if key.present?
    end
end

class ApplicationController < ActionController::Base
  include NullByteRefusal
  include FirstRun
  include Authentication
  include RoleRequired
  include RateLimited

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private
    def render_not_found
      render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
    end
end

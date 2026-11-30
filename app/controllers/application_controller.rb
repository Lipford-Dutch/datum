class ApplicationController < ActionController::Base
  include DiskFullRefusal # M15: first, so every other rescue_from is asked before it
  include NullByteRefusal
  include FirstRun
  include Authentication
  include RoleRequired
  include RateLimited
  include BusyWorkspace

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private
    def render_not_found
      if request.format.json?
        head :not_found
      else
        render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
      end
    end

    # Values and options arrive as nested params of any shape; the objects
    # they go to (Rows::Write, Fields::Shape) accept only known keys and cast
    # every value, so they are passed on as plain hashes.
    def plain(value)
      value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value
    end
end

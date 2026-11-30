# M14: what makes datum an installable web app. All three are the same for
# everyone and hold no member's data, so they skip sign-in and first run
# (a browser fetches the manifest without cookies).
class PwaController < ActionController::Base
  # The manifest and service worker are fetched by the browser itself, not
  # through a form; no session is read or written.
  skip_forgery_protection

  def manifest
    expires_in 1.day, public: true
    render template: "pwa/manifest", formats: :json, content_type: "application/manifest+json", layout: false
  end

  # Served from the root so its scope is the whole app. Never cached by the
  # browser's HTTP cache, so a new version is picked up on the next visit.
  def service_worker
    response.headers["Cache-Control"] = "no-cache"
    render template: "pwa/service_worker", formats: :js, content_type: "text/javascript", layout: false
  end

  # The page the service worker shows when a page cannot be reached.
  def offline
    render template: "pwa/offline", formats: :html, layout: false
  end
end

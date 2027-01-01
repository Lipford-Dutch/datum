# Signing in and out with a session cookie, the Rails 8 way.
module Authentication
  extend ActiveSupport::Concern

  SESSION_COOKIE = :datum_sign_in
  PREVIOUS_SESSION_COOKIE = :datum_session_id # removed when next seen
  LEGACY_SESSION_COOKIE = :session_id # other apps on the same host may use this name
  DOWNLOAD_CONTROLLERS = %w[
    pages/views/exports
    exports/downloads
    imports/reports
  ].freeze

  included do
    before_action :require_authentication
    helper_method :authenticated?, :returning_to_download?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    # Says whom an answer is for, so a page never takes in one for somebody else
    # (app/javascript/signed_in.js). Only on answers already marked no-store for
    # a signed-in member, or "nobody" when signed out.
    def process_action(*)
      super
      if Current.member
        if response.cache_control[:no_store] || response.headers["Cache-Control"].to_s.include?("no-store")
          response.headers["X-Signed-In-As"] = Current.member.id.to_s
        end
      else
        response.headers["X-Signed-In-As"] = "nobody"
      end
    end

    def authenticated?
      resume_session
    end

    # M14: what a signed-in member is sent is never kept by the browser (or a
    # proxy), so after signing out, the back button asks again and gets the
    # sign-in page, on a shared phone as anywhere.
    def require_authentication
      return request_authentication unless resume_session

      no_store
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      cookies.delete(PREVIOUS_SESSION_COOKIE) if cookies.key?(PREVIOUS_SESSION_COOKIE)
      secret = cookies.signed[SESSION_COOKIE]
      if (session = Session.resume(secret))
        set_session_cookie(secret) if session.mark_active
        session
      end
    end

    # The grid's JSON gets 401; a browser goes to sign in and comes back.
    def request_authentication
      return head(:unauthorized) if request.format.json?

      session[:return_to_after_authenticating] = request.fullpath if page_visit?
      redirect_to new_session_path
    end

    # Only a top-level GET navigation (or a Turbo Drive HTML visit) is worth
    # returning to: not a form post, Turbo frame, XHR, prefetch, turbo-stream,
    # or browser subresource. Clients that send no Sec-Fetch-Dest (curl, older
    # browsers) count as navigations.
    def page_visit?
      accept = request.headers["Accept"].to_s
      dest = request.headers["Sec-Fetch-Dest"].to_s
      request.get? && !request.xhr? && request.headers["Turbo-Frame"].blank? && !prefetch? &&
        !accept.include?("turbo-stream") &&
        (dest.blank? || dest == "document" || (dest == "empty" && accept.include?("text/html")))
    end

    # Turbo sends X-Sec-Purpose; browsers send Sec-Purpose.
    def prefetch?
      %w[X-Sec-Purpose Sec-Purpose].any? { |name| request.headers[name].to_s.start_with?("prefetch") }
    end

    def after_authentication_url
      path = session.delete(:return_to_after_authenticating)
      safe_return_path?(path) ? path : root_url
    end

    def safe_return_path?(path)
      path.is_a?(String) && path.start_with?("/") && !path.start_with?("//", "/\\")
    end

    def returning_to_download?
      path = session[:return_to_after_authenticating]
      return false unless safe_return_path?(path)

      route = Rails.application.routes.recognize_path(path.split(/[?#]/, 2).first, method: :get)
      DOWNLOAD_CONTROLLERS.include?(route[:controller])
    rescue ActionController::RoutingError
      false
    end

    def start_new_session_for(member)
      member.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        set_session_cookie(session.secret)
      end
    end

    # HttpOnly and SameSite=Lax; it lasts as long as the session may sit idle.
    def set_session_cookie(secret)
      cookies.signed[SESSION_COOKIE] = {
        value: secret, httponly: true, same_site: :lax, secure: request.ssl?,
        expires: Session::IDLE_LIMIT.from_now
      }
    end

    def terminate_session
      if (ended = Current.session)
        ended.destroy
        ended.member.disconnect # live updates stop with it
      end
      Current.session = nil
      cookies.delete(SESSION_COOKIE)
      cookies.delete(PREVIOUS_SESSION_COOKIE)
      cookies.delete(LEGACY_SESSION_COOKIE)
    end
end

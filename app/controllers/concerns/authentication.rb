# Signing in and out with a session cookie, the Rails 8 way.
module Authentication
  extend ActiveSupport::Concern

  # A name no earlier version reads. Its names before open nothing now:
  # datum's own goes when it is next seen, and both go on signing out.
  SESSION_COOKIE = :datum_sign_in
  PREVIOUS_SESSION_COOKIE = :datum_session_id
  LEGACY_SESSION_COOKIE = :session_id # other apps on the same host may use this name

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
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

      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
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
      cookies.delete(SESSION_COOKIE)
      cookies.delete(PREVIOUS_SESSION_COOKIE)
      cookies.delete(LEGACY_SESSION_COOKIE)
    end
end

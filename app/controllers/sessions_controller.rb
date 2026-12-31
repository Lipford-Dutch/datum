class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create check ]
  limit_tries only: :create, by: -> { params[:email].to_s.strip.downcase }, redirect: -> { new_session_path }
  layout "signed_out"

  def new
    redirect_to root_path if authenticated?
  end

  def create
    if member = Member.sign_in(email: params[:email], password: params[:password])
      start_new_session_for member
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "That email and password do not match an active member."
    end
  end

  # A page returning from the browser's store or a background tab asks whether
  # its member is still signed in. Does not renew the session, is never cached,
  # and answers "no" identically for every missing, malformed, unknown, other or
  # signed-out caller.
  def check
    member_id = Session.resume(cookies.signed[Authentication::SESSION_COOKIE])&.member_id
    no_store
    given = params[:member]
    same = member_id.present? && given.is_a?(String) &&
      ActiveSupport::SecurityUtils.secure_compare(member_id.to_s, given)
    render plain: same ? "yes" : "no"
  end

  def destroy
    terminate_session
    flash[:signed_out] = true
    redirect_to new_session_path, status: :see_other
  end
end

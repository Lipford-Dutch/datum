class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }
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

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end

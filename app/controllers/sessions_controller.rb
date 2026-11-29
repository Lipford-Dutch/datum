class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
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

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end

# Opening a password reset link an owner made: the member sets a new password.
class PasswordResetsController < ApplicationController
  allow_unauthenticated_access
  limit_tries only: :update, by: -> { PasswordReset.digest(params[:token]) }, redirect: -> { new_session_path }
  before_action :set_password_reset
  rescue_from OneTimeLink::Unusable, with: :render_unusable
  layout "signed_out"

  def show
  end

  def update
    if @password_reset.redeem(**params.expect(member: %i[ password password_confirmation ]).to_h.symbolize_keys)
      terminate_session
      start_new_session_for @password_reset.member
      redirect_to root_path, notice: "Your password is changed."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private
    def set_password_reset
      @password_reset = PasswordReset.find_by_token(params[:token])
      render_unusable unless @password_reset&.usable?
    end

    def render_unusable
      render :unusable, status: :gone
    end
end

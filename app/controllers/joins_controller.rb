# Opening an invite link: the new member gives a name, email and password.
class JoinsController < ApplicationController
  allow_unauthenticated_access
  limit_tries only: :create, by: -> { Invite.digest(params[:token]) }, redirect: -> { new_session_path }
  before_action :set_invite
  rescue_from OneTimeLink::Unusable, with: :render_unusable
  layout "signed_out"

  def show
    @member = Member.new
  end

  def create
    @member = @invite.accept(**params.expect(member: %i[ name email password password_confirmation ]).to_h.symbolize_keys)
    if @member.persisted?
      start_new_session_for @member
      redirect_to root_path, notice: "Welcome to datum, #{@member.name}."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private
    def set_invite
      @invite = Invite.find_by_token(params[:token])
      render_unusable unless @invite&.usable?
    end

    def render_unusable
      render :unusable, status: :gone
    end
end

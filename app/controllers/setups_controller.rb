# First run: creates the owner. Answers 404 once any member exists.
class SetupsController < ApplicationController
  allow_before_setup
  allow_unauthenticated_access
  before_action :require_no_members
  rescue_from Member::AlreadySetUp, with: :render_not_found
  layout "signed_out"

  def show
    @member = Member.new
  end

  def create
    @member = Member.set_up_owner(params.expect(member: %i[ name email password password_confirmation ]))
    if @member.persisted?
      start_new_session_for @member
      redirect_to root_path, notice: "Welcome to datum. You are the owner."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private
    def require_no_members
      render_not_found if Member.exists?
    end
end

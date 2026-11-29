# Deactivating a member ends their sessions at once; reactivating lets them sign in again.
class Members::DeactivationsController < Members::BaseController
  before_action :set_member

  def create
    if @member.deactivate
      redirect_to members_path, notice: "#{@member.name} is deactivated and signed out."
    else
      redirect_to members_path, alert: @member.errors.full_messages.to_sentence
    end
  end

  def destroy
    @member.reactivate
    redirect_to members_path, notice: "#{@member.name} can sign in again."
  end
end

# A one-time password reset link for a member, to copy and hand to them.
class Members::ResetLinksController < Members::BaseController
  before_action :set_member

  def create
    if @member.active?
      reset = @member.password_resets.create!(created_by: Current.member)
      redirect_to members_path, flash: { link: password_reset_url(token: reset.token),
        link_label: "Password reset link for #{@member.name}. It works once, within 24 hours." }
    else
      redirect_to members_path, alert: "Reactivate #{@member.name} before making a reset link."
    end
  end
end

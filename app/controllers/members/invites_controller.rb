# Invite links: made for a role, copied by the owner, revocable until used.
class Members::InvitesController < Members::BaseController
  def create
    invite = Invite.new(role: params.expect(invite: [ :role ])[:role], created_by: Current.member)
    if invite.save
      redirect_to members_path, flash: { link: join_url(token: invite.token),
        link_label: "Invite link for a new #{invite.role}. It works once, within 7 days." }
    else
      redirect_to members_path, alert: "Choose a role for the invite."
    end
  end

  def destroy
    Invite.find(params[:id]).revoke
    redirect_to members_path, notice: "The invite link is revoked."
  end
end

# The members page: owners only.
class MembersController < ApplicationController
  require_role :owner
  before_action :set_member, only: :update

  def index
    @members = Member.people.order(:name) # agents are on the Agents screen (M11)
    @invites = Invite.pending.includes(:created_by)
  end

  def update
    if @member.change_role(params.expect(member: [ :role ])[:role])
      redirect_to members_path, notice: "#{@member.name} now has the role #{@member.role}."
    else
      redirect_to members_path, alert: @member.errors.full_messages.to_sentence
    end
  end

  private
    def set_member
      @member = Member.people.find(params[:id])
    end
end

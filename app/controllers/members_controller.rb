# The members page: owners only.
class MembersController < ApplicationController
  require_role :owner
  before_action :set_member, only: :update

  def index
    @members = Member.people.present.order(:name) # agents are on the Agents screen (M11); removed members are gone (#54)
    @invites = Invite.pending.includes(:created_by)
  end

  def update
    if @member.change_role(params.expect(member: [ :role ])[:role])
      redirect_to members_path, notice: role_notice
    else
      redirect_to members_path, alert: @member.errors.full_messages.to_sentence
    end
  end

  private
    def set_member
      @member = Member.people.present.find(params[:id])
    end

    # A member made a viewer loses their agents (#54): the notice says so.
    def role_notice
      notice = "#{@member.name} now has the role #{@member.role}."
      retired = @member.agents_retired.to_i
      return notice if retired.zero?

      "#{notice} #{retired == 1 ? "Their agent is" : "Their #{retired} agents are"} deactivated and their tokens revoked: viewers cannot have agents."
    end
end

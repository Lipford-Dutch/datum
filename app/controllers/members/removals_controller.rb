# Removing a member for good (#54): the rules are in Member#remove.
class Members::RemovalsController < Members::BaseController
  before_action :set_member

  def create
    if @member.remove(by: Current.member)
      redirect_to members_path, notice: "#{@member.name} is removed. Their email can be invited again, as a new member."
    else
      redirect_to members_path, alert: @member.errors.full_messages.to_sentence
    end
  end
end

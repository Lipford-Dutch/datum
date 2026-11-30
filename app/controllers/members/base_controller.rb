# Every action under the members page is for owners only.
class Members::BaseController < ApplicationController
  require_role :owner

  private
    def set_member
      @member = Member.people.present.find(params[:member_id])
    end
end

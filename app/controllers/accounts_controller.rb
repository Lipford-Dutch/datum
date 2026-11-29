# The signed-in member's own name.
class AccountsController < ApplicationController
  def show
    @member = Current.member
  end

  def update
    @member = Current.member
    if @member.update(params.expect(member: [ :name ]))
      redirect_to account_path, notice: "Your name is saved."
    else
      render :show, status: :unprocessable_entity
    end
  end
end

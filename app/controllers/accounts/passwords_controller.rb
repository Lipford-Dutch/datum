# Changing your own password. Every other session of yours ends.
class Accounts::PasswordsController < ApplicationController
  def update
    @member = Current.member
    if @member.change_password(**params.expect(member: %i[ current_password password password_confirmation ]).to_h.symbolize_keys, keeping: Current.session)
      redirect_to account_path, notice: "Your password is changed. Your other sessions are signed out."
    else
      render "accounts/show", status: :unprocessable_entity
    end
  end
end

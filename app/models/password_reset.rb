# A one-time link an owner makes so a member can set a new password.
class PasswordReset < ApplicationRecord
  include OneTimeLink

  LIFETIME = 24.hours

  belongs_to :member
  belongs_to :created_by, class_name: "Member"

  # A new link replaces any earlier one for the same member.
  before_create { member.password_resets.usable.update_all(revoked_at: Time.current) }

  def usable? = super && member.active?

  # Sets the new password and ends every session the member had. False with
  # errors on the member if the password was refused (the link still works).
  # Raises OneTimeLink::Unusable.
  def redeem(password: nil, password_confirmation: nil)
    raise Unusable unless member.active?

    transaction do
      claim!
      member.set_password(password, password_confirmation) or raise ActiveRecord::RecordInvalid
      member.sessions.destroy_all
    end
    member.disconnect
    true
  rescue ActiveRecord::RecordInvalid
    false
  end
end

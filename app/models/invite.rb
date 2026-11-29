# A link an owner hands to someone so they can join with a role.
class Invite < ApplicationRecord
  include OneTimeLink

  LIFETIME = 7.days

  belongs_to :created_by, class_name: "Member"
  belongs_to :member, optional: true

  validates :role, inclusion: { in: Member::ROLES }

  scope :pending, -> { usable.order(:created_at) }

  # Creates the member with this invite's role and uses the invite up.
  # Returns the member, unsaved with errors if the details were invalid
  # (the invite then still works). Raises OneTimeLink::Unusable.
  def accept(name: nil, email: nil, password: nil, password_confirmation: nil)
    member = Member.new(name:, email:, password:, password_confirmation:, role:)
    transaction do
      claim!
      member.save!
      update!(member: member)
    end
    member
  rescue ActiveRecord::RecordInvalid
    member
  rescue ActiveRecord::RecordNotUnique
    member.errors.add(:email, :taken)
    member
  end
end

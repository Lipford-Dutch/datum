# A person (or, from M11, an agent) with a role in the workspace.
class Member < ApplicationRecord
  ROLES = %w[owner editor viewer].freeze
  KINDS = %w[person].freeze # agent arrives in M11
  PASSWORD_MINIMUM = 12

  # Raised when the first owner is set up a second time.
  class AlreadySetUp < StandardError; end

  include ActionText::Attachable # a mention in a comment or a page body (Mentions)

  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :password_resets, dependent: :destroy

  normalizes :email, with: -> { it.strip.downcase }
  normalizes :name, with: -> { it.strip }

  validates :name, presence: true, length: { maximum: 100 }
  validates :email, presence: true, uniqueness: true, length: { maximum: 254 },
    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validates :password, length: { minimum: PASSWORD_MINIMUM }, allow_nil: true
  validates :password, presence: true, on: :password_change
  validates :role, inclusion: { in: ROLES, message: "must be owner, editor or viewer" }
  validates :kind, inclusion: { in: KINDS }
  validate :keeps_an_active_owner, on: :update

  # A role change or (re)activation can lower what a member may see: their
  # open table streams ask Access again (TableChannel).
  after_update_commit :recheck_access, if: -> { saved_change_to_role? || saved_change_to_deactivated_at? }

  scope :active, -> { where(deactivated_at: nil) }
  scope :owners, -> { where(role: "owner") }

  # First run: creates the owner, only while the workspace has no members.
  # Reads uncached: the request has already asked the same question, and a
  # cached answer from before the IMMEDIATE transaction would let two
  # setups at once both through.
  def self.set_up_owner(attributes)
    member = new(attributes.merge(role: "owner"))
    transaction do
      raise AlreadySetUp if uncached { exists? }
      member.save
    end
    member
  end

  # The active member with this email and password, or nil. The same nil
  # whichever detail was wrong.
  def self.sign_in(email:, password:)
    member = authenticate_by(email: email.to_s, password: password.to_s)
    member if member&.active?
  end

  # Role predicates. Each role can do what the ones below it can, and a
  # deactivated member can do nothing.
  def owner? = active? && role == "owner"
  def editor? = active? && role.in?(%w[owner editor])
  def viewer? = active? && role.in?(ROLES)

  def active? = deactivated_at.nil?

  # The stream that tells this member's open subscriptions to check their access again.
  def access_stream = "access:member:#{id}"

  # A mention reads as the member's name now, whatever it was when written.
  def to_attachable_partial_path = "members/mention"
  def attachable_content_type = Mentions::CONTENT_TYPE
  def attachable_plain_text_representation(_caption = nil) = "@#{name}"

  def change_role(new_role) = update(role: new_role)

  # Keeps the record (the change log points at it), ends every session and
  # revokes any reset link, so none works again after reactivation. Open live
  # update connections are closed too; they cannot reconnect without a session.
  def deactivate
    deactivated = transaction do
      update(deactivated_at: Time.current) or raise ActiveRecord::Rollback
      sessions.destroy_all
      password_resets.usable.update_all(revoked_at: Time.current)
      true
    end || false
    ActionCable.server.remote_connections.where(current_member: self).disconnect(reconnect: false) if deactivated
    deactivated
  end

  def reactivate = update(deactivated_at: nil)

  # Needs the current password; ends every session but the one kept.
  def change_password(current_password: nil, password: nil, password_confirmation: nil, keeping: nil)
    transaction do
      set_password(password, password_confirmation, challenge: current_password) or raise ActiveRecord::Rollback
      sessions.where.not(id: keeping).destroy_all
      true
    end || false
  end

  # Sets a new password, refusing a blank one; with challenge, only if it is
  # the current password. Saves and answers true or false.
  def set_password(password, password_confirmation, challenge: nil)
    self.password_challenge = challenge.to_s unless challenge.nil?
    assign_attributes(password: password.to_s, password_confirmation: password_confirmation.to_s)
    save(context: :password_change)
  end

  private
    def recheck_access
      ActionCable.server.broadcast(access_stream, Page::Broadcasts::RECHECK)
    end

    # The workspace always keeps one active owner. This runs inside the save's
    # transaction, which SQLite begins IMMEDIATE, so two requests that would
    # each remove one of the last two owners are checked one after the other.
    # Uncached, so the answer comes from inside that transaction.
    def keeps_an_active_owner
      was_active_owner = role_was == "owner" && deactivated_at_was.nil?
      return unless was_active_owner && !(role == "owner" && deactivated_at.nil?)

      unless Member.uncached { Member.active.owners.where.not(id: id).exists? }
        errors.add(:base, "The workspace needs at least one active owner")
      end
    end
end

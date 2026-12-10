# A person or an agent with a role in the workspace.
#
# M11: an agent is a member a person adds for a program to act as: it has a
# name, a role and an owner (the person who added it), and API tokens; it
# has no email or password and never signs in to the web. Its role is at
# most its owner's: the role predicates read the lower of the two, and when
# the owner is demoted or deactivated their agents' roles fall with them
# (Member#change_role, #deactivate). Nothing may assume a member has an
# email or a password: an agent has neither.
#
# #54: only owners and editors have agents. A viewer adds none, and a member
# made a viewer loses theirs at once (deactivated, tokens revoked). An
# owner may remove a member for good (#remove): the row stays as a
# tombstone, so the change log, comments and pages they made keep their
# name, but it has no email, password, access, list places or agents.
class Member < ApplicationRecord
  ROLES = %w[owner editor viewer].freeze
  KINDS = %w[person agent].freeze
  PASSWORD_MINIMUM = 12

  # Raised when the first owner is set up a second time.
  class AlreadySetUp < StandardError; end

  include ActionText::Attachable # a mention in a comment or a page body (Mentions)

  # A person's password; an agent has none (its validations are below, for people only).
  has_secure_password validations: false
  has_many :sessions, dependent: :destroy
  has_many :password_resets, dependent: :destroy
  # M11: a person's agents, and an agent's tokens.
  belongs_to :owner, class_name: "Member", optional: true
  has_many :agents, -> { where(kind: "agent") }, class_name: "Member", foreign_key: :owner_id, inverse_of: :owner
  has_many :tokens, dependent: :delete_all

  normalizes :email, with: -> { it.strip.downcase }
  normalizes :name, with: -> { it.strip }

  validates :name, presence: true, length: { maximum: 100 }
  validates :email, presence: true, uniqueness: true, length: { maximum: 254 },
    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }, if: -> { person? && !removed? }
  validates :email, absence: true, unless: -> { person? && !removed? }
  validates :password, length: { minimum: PASSWORD_MINIMUM }, allow_nil: true
  validates :password, presence: true, on: :password_change
  validates :role, inclusion: { in: ROLES, message: "must be owner, editor or viewer" }
  validates :kind, inclusion: { in: KINDS }
  validate :password_as_has_secure_password, if: -> { person? && !removed? }
  validate :agent_fits_owner, if: :agent?
  validates_confirmation_of :password, allow_nil: true, if: :person?
  validate :keeps_an_active_owner, on: :update
  validate(on: :update) { errors.add(:kind, "cannot change") if kind_changed? }

  # A role change or (re)activation can lower what a member may see: their
  # open table streams ask Access again (TableChannel).
  after_update_commit :recheck_access, if: -> { saved_change_to_role? || saved_change_to_deactivated_at? }

  scope :active, -> { where(deactivated_at: nil) }
  scope :present, -> { where(removed_at: nil) } # not removed (#54)
  scope :owners, -> { where(role: "owner") }
  scope :people, -> { where(kind: "person") }
  scope :agents_only, -> { where(kind: "agent") }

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
    member if member&.active? && member.person?
  end

  # M11: adds an agent for owner (a person), with a role at most theirs.
  def self.add_agent(owner:, name:, role:)
    create(kind: "agent", owner: owner, name: name, role: role.to_s)
  end

  def person? = kind == "person"
  def agent? = kind == "agent"

  # Role predicates. Each role can do what the ones below it can, and a
  # deactivated member can do nothing. An agent's role is read as at most
  # its owner's, so it never exceeds theirs even before its stored role
  # has been lowered.
  def owner? = active? && effective_role == "owner"
  def editor? = active? && effective_role.in?(%w[owner editor])
  def viewer? = active? && effective_role.in?(ROLES)

  # An agent is active only while its owner is, and is an owner or editor
  # (a viewer has no agents, #54).
  def active? = deactivated_at.nil? && removed_at.nil? && (!agent? || owner&.editor? || false)

  def removed? = removed_at.present?

  # #54: whether this member may have agents and tokens: an active owner or
  # editor who is a person.
  def may_have_agents? = person? && editor?

  # The role this member acts with: an agent's, capped by its owner's.
  def effective_role
    return role unless agent?

    [ role, owner&.effective_role ].compact.max_by { ROLES.index(it) || ROLES.size }
  end

  # How the member is named wherever others see who did something: the
  # change log, comments, notifications and person pickers. An agent is
  # marked as one, with its owner's name.
  def label = agent? ? "#{name} (agent of #{owner&.name || "a former member"})" : name

  # M11: who may do what with an agent. Its owner changes its role and its
  # tokens; its owner or any workspace owner may see it and deactivate it.
  def manages?(agent) = person? && active? && agent.agent? && agent.owner_id == id
  def oversees?(agent) = manages?(agent) || (person? && owner? && agent.agent?)

  # The agents this person may see: their own, or every agent for an owner.
  def visible_agents
    return Member.none unless person? && active?

    (owner? ? Member.agents_only : agents).present.includes(:owner, :tokens).order(:name, :id)
  end

  # Whether role is no higher than this member's own (what an agent of theirs may have).
  def role_allows?(other) = ROLES.index(other.to_s).then { it && it >= ROLES.index(effective_role) }

  # The stream that tells this member's open subscriptions to check their access again.
  def access_stream = "access:member:#{id}"

  # A mention reads as the member's name now, whatever it was when written.
  def to_attachable_partial_path = "members/mention"
  def attachable_content_type = Mentions::CONTENT_TYPE
  def attachable_plain_text_representation(_caption = nil) = "@#{name}"

  # How many agents the last change_role deactivated (a member made a viewer).
  attr_reader :agents_retired

  # A person's agents fall with them: none keeps a role above the new one.
  # Made a viewer, they lose their agents and those agents' tokens (#54).
  def change_role(new_role)
    @agents_retired = 0
    transaction do
      raise ActiveRecord::Rollback if removed?

      update(role: new_role) or raise ActiveRecord::Rollback
      lower_agents
      @agents_retired = retire_agents if person? && role == "viewer"
      true
    end || false
  end

  # #54: removes a person for good, by an owner (by). Deactivates them
  # first (sessions, reset links, agents, rules, live connections), then
  # keeps the row as a tombstone: the name stays for the history, the email
  # is freed for a new invite, the password goes, they leave every page's
  # list, their agents are removed and every token of theirs revoked, and
  # invites they made are revoked. Their notifications go. Refused for
  # oneself, an agent, and the last active owner.
  def remove(by:)
    return refuse("You cannot remove yourself") if by == self
    return refuse("Only a person can be removed here") unless person?
    return true if removed?

    removed = transaction do
      if active?
        deactivate or raise ActiveRecord::Rollback
      end
      retire_agents
      agent_ids = Member.where(owner_id: id).ids
      Member.where(id: agent_ids).update_all(removed_at: Time.current, updated_at: Time.current)
      Share.where(member_id: [ id, *agent_ids ]).delete_all
      Notification.where(member_id: id).delete_all
      Invite.usable.where(created_by_id: id).find_each(&:revoke)
      update_columns(removed_at: Time.current, email: nil, password_digest: nil, updated_at: Time.current)
      true
    end || false
    errors.add(:base, "The workspace needs at least one active owner") if !removed && errors.empty?
    removed
  end

  # Keeps the record (the change log points at it), ends every session and
  # revokes any reset link, so none works again after reactivation. Open live
  # update connections are closed too; they cannot reconnect without a session.
  # A person's agents are deactivated with them (and stay so on reactivation).
  def deactivate
    deactivated = transaction do
      update(deactivated_at: Time.current) or raise ActiveRecord::Rollback
      sessions.destroy_all
      password_resets.usable.update_all(revoked_at: Time.current)
      agents.active.find_each(&:deactivate) if person?
      Rules::Breaks.member_deactivated(self) # M12: rules it made or notifies switch off, saying why
      IdempotencyKey.where(member_id: id).delete_all if agent?
      true
    end || false
    disconnect(reconnect: false) if deactivated
    deactivated
  end

  # Closes this member's open live update connections. A browser still signed
  # in connects again by itself; one whose session has ended cannot.
  def disconnect(reconnect: true)
    ActionCable.server.remote_connections.where(current_member: self).disconnect(reconnect: reconnect)
  end

  def reactivate
    return refuse("#{name} was removed and cannot come back. #{agent? ? "Add a new agent" : "Invite them again"}") if removed?
    return refuse("#{name} acts for #{owner&.name || "a former member"}, who may not have agents now") if agent? && !owner&.may_have_agents?

    update(deactivated_at: nil)
  end

  # Needs the current password; ends every session but the one kept.
  def change_password(current_password: nil, password: nil, password_confirmation: nil, keeping: nil)
    changed = transaction do
      set_password(password, password_confirmation, challenge: current_password) or raise ActiveRecord::Rollback
      sessions.where.not(id: keeping).destroy_all
      true
    end || false
    disconnect if changed
    changed
  end

  # Sets a new password, refusing a blank one; with challenge, only if it is
  # the current password. Saves and answers true or false.
  def set_password(password, password_confirmation, challenge: nil)
    self.password_challenge = challenge.to_s unless challenge.nil?
    assign_attributes(password: password.to_s, password_confirmation: password_confirmation.to_s)
    save(context: :password_change)
  end

  private
    def refuse(message)
      errors.add(:base, message)
      false
    end

    # Deactivates this person's active agents and revokes every usable
    # token they hold; answers how many agents were active.
    def retire_agents
      retired = agents.active.to_a
      retired.each(&:deactivate)
      Token.usable.where(member_id: agents.select(:id)).update_all(revoked_at: Time.current, updated_at: Time.current)
      retired.size
    end

    def lower_agents
      return unless person?

      allowed = ROLES.drop(ROLES.index(role) || 0)
      agents.where.not(role: allowed).find_each { it.update!(role: role) }
    end

    # What has_secure_password checks, for people only: a password to begin
    # with, no longer than bcrypt takes, and the current one when a
    # challenge is given (the confirmation is checked above).
    def password_as_has_secure_password
      errors.add(:password, :blank) if password_digest.blank?
      errors.add(:password, :password_too_long) if password.present? && password.bytesize > ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED
      if password_challenge
        unless password_digest_was.present? && BCrypt::Password.new(password_digest_was).is_password?(password_challenge)
          errors.add(:password_challenge)
        end
      end
    end

    # An agent has an owner, a person, and a role no higher than theirs; it
    # has no password.
    def agent_fits_owner
      errors.add(:base, "An agent has no password") if password_digest.present?
      return errors.add(:base, "An agent needs a person as its owner") unless owner&.person?
      return errors.add(:base, "#{owner.name} is deactivated and cannot add agents") if new_record? && !owner.active?
      return errors.add(:base, "A viewer cannot have agents") if new_record? && !owner.may_have_agents?
      return unless will_save_change_to_role? || new_record?

      errors.add(:role, "can be at most #{owner.effective_role}, the role of #{owner.name}") unless owner.role_allows?(role)
    end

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

      return if agent? # the workspace's owner is always a person

      unless Member.uncached { Member.active.people.owners.where.not(id: id).exists? }
        errors.add(:base, "The workspace needs at least one active owner")
      end
    end
end

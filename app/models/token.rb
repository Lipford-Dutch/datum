# An agent's API token (M11). Shown once, when it is made; only a SHA-256
# digest is kept, so the database holds no usable copy. A token has a name,
# an optional expiry, and records when and from where it was last used. It
# works only for the API and MCP (Authorization: Bearer), never for the web,
# and stops at once when revoked, when it expires, or when its agent (or the
# agent's owner) is deactivated.
class Token < ApplicationRecord
  PREFIX = "datum_".freeze
  NAME_MAXIMUM = 100
  EXPIRY_DAYS = 1..3650
  TOUCH_EVERY = 1.minute # last used is written at most this often, or when the address changes

  belongs_to :member

  attr_reader :token

  normalizes :name, with: -> { it.to_s.squish }

  validates :name, presence: { message: "is needed" }, length: { maximum: NAME_MAXIMUM }
  validate { errors.add(:base, "Only an agent has API tokens") unless member&.agent? }
  # #54: viewers have no agents, so no tokens either.
  validate(on: :create) { errors.add(:base, "Only an owner's or an editor's agent can have tokens") if member&.agent? && !member.owner&.may_have_agents? }

  before_validation :generate_token, on: :create

  scope :usable, -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

  # The usable token for this text whose agent is active, or nil: the same
  # nil whether the text is unknown, revoked, expired, or its agent cannot act.
  def self.authenticate(text)
    return if text.blank? || !text.start_with?(PREFIX) || text.bytesize > 200

    found = usable.includes(member: :owner).find_by(token_digest: digest(text))
    found if found&.member&.agent? && found.member.active?
  end

  # Adds a token for agent; expires_in_days blank means it does not expire.
  def self.issue(agent, name:, expires_in_days: nil)
    days = expires_in_days.to_s.strip
    token = new(member: agent, name: name)
    if days.present?
      number = Integer(days, 10) rescue nil
      return token.tap { it.errors.add(:base, "Expiry must be a whole number of days from #{EXPIRY_DAYS.min} to #{EXPIRY_DAYS.max}") } unless EXPIRY_DAYS.cover?(number)

      token.expires_at = number.days.from_now
    end
    token.save
    token
  end

  def usable? = revoked_at.nil? && (expires_at.nil? || expires_at.future?)

  def revoke = update!(revoked_at: Time.current)

  # Records a use, at most once a minute unless the address changed.
  def used_from(address)
    return if last_used_at&.after?(TOUCH_EVERY.ago) && last_used_ip == address

    DiskFull.tolerate { update_columns(last_used_at: Time.current, last_used_ip: address) } # M15: a read goes on when the disk is full
  end

  private
    def generate_token
      @token = "#{PREFIX}#{SecureRandom.base58(32)}"
      self.token_digest = self.class.digest(@token)
    end
end

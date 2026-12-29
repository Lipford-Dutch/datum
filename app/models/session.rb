# A signed-in browser. It ends after IDLE_LIMIT without use, or at once when
# its member is deactivated. Its cookie carries a secret of its own, of which
# only a digest is kept: an id alone, which a restored database may give out
# again, opens nothing.
class Session < ApplicationRecord
  IDLE_LIMIT = 30.days
  TOUCH_EVERY = 1.hour

  belongs_to :member

  attr_reader :secret # for the cookie; known only when the session is made

  before_validation(on: :create) do
    self.last_active_at ||= Time.current
    @secret = "s#{SecureRandom.base58(32)}" # always starts with a letter
    self.secret_digest = self.class.digest(@secret)
  end

  scope :fresh, -> { where(last_active_at: IDLE_LIMIT.ago..) }
  scope :expired, -> { where(last_active_at: ...IDLE_LIMIT.ago) } # removed daily (RemoveOldSessionsJob)

  def self.digest(secret) = OpenSSL::Digest::SHA256.hexdigest(secret)

  # The session with this secret if it is still in use and its member active.
  # A cookie from before sessions had secrets holds an id, a number.
  def self.resume(secret)
    fresh.joins(:member).merge(Member.active.people).find_by(secret_digest: digest(secret)) if secret.is_a?(String)
  end

  # Records use at most once per TOUCH_EVERY. True when it did.
  def mark_active
    return false if last_active_at > TOUCH_EVERY.ago

    DiskFull.tolerate(returning: false) { update_column(:last_active_at, Time.current) } # M15: a read goes on when the disk is full
  end
end

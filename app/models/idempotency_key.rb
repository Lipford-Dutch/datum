# The first answer to an API POST sent with an Idempotency-Key (M11), so a
# retry of the same request within LIFETIME gets that answer again instead
# of doing the work twice. Keys belong to the agent. The key is claimed by
# inserting it before the work starts (unique per agent), so of two
# requests at once with one key only one does the work; the other is told
# to try again. The same key with a different request is refused.
class IdempotencyKey < ApplicationRecord
  LIFETIME = 24.hours
  MAXIMUM = 255

  belongs_to :member

  scope :fresh, -> { where(created_at: LIFETIME.ago..) }

  def self.fingerprint(request)
    OpenSSL::Digest::SHA256.hexdigest([ request.method, request.path, request.raw_post.to_s ].join("\n"))
  end

  # The stored key, or a new claim; nil when another request holds it now.
  def self.claim(member, key, fingerprint)
    where(member: member).where(created_at: ...LIFETIME.ago).delete_all
    create!(member: member, key: key, fingerprint: fingerprint, created_at: Time.current)
  rescue ActiveRecord::RecordNotUnique
    find_by(member: member, key: key)
  end

  def answered? = status.present?
end

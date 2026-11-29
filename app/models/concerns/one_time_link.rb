# A link that works once, until it expires or is revoked. Only a SHA-256
# digest of its token is stored, so the database holds no usable copy; the
# token itself exists only on the instance that created it.
module OneTimeLink
  extend ActiveSupport::Concern

  # Raised when a used, expired or revoked link is redeemed.
  class Unusable < StandardError; end

  included do
    attr_reader :token

    before_validation :generate_token, on: :create
    validates :token_digest, :expires_at, presence: true

    scope :usable, -> { where(used_at: nil, revoked_at: nil).where(expires_at: Time.current..) }
  end

  class_methods do
    def digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

    def find_by_token(token)
      find_by(token_digest: digest(token)) if token.present?
    end
  end

  def usable? = used_at.nil? && revoked_at.nil? && expires_at.future?

  def revoke = update(revoked_at: Time.current)

  private
    # Marks the link used with one conditional UPDATE, so of two requests at
    # once only one gets it. Call inside the transaction that does the work.
    def claim!
      now = Time.current
      claimed = self.class.usable.where(id: id).update_all(used_at: now, updated_at: now)
      raise Unusable unless claimed == 1

      reload
    end

    def generate_token
      @token = SecureRandom.urlsafe_base64(32)
      self.token_digest = self.class.digest(@token)
      self.expires_at ||= self.class::LIFETIME.from_now
    end
end

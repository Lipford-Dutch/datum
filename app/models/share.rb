# A grant on one page that its child pages inherit: to a member at a level
# (view or edit), or by public link. A member share counts only on a
# restricted page; a public link shows its page and what is under it, read
# only, to anyone holding it. Only a SHA-256 digest of a link's token is
# stored, so a link is shown once, when it is made. Changes go through Sharing.
class Share < ApplicationRecord
  LEVELS = %w[view edit].freeze

  belongs_to :page
  belongs_to :member, optional: true
  belongs_to :created_by, class_name: "Member"

  attr_reader :token

  validates :level, inclusion: { in: LEVELS }, if: :member_id
  validates :level, absence: true, unless: :member_id
  validates :token_digest, presence: true, unless: :member_id
  validates :token_digest, absence: true, if: :member_id

  scope :for_members, -> { where.not(member_id: nil) }
  scope :links, -> { where(member_id: nil) }
  scope :switched_on, -> { where(revoked_at: nil) }

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

  # The public link this token opens, if it is switched on.
  def self.find_link(token)
    links.switched_on.find_by(token_digest: digest(token)) if token.present?
  end

  # A new public link for page; its token is readable once, on this instance.
  def self.new_link(page:, created_by:)
    token = SecureRandom.urlsafe_base64(32)
    new(page: page, created_by: created_by, token_digest: digest(token)).tap { it.instance_variable_set(:@token, token) }
  end

  def link? = member_id.nil?
  def edit? = level == "edit"
end

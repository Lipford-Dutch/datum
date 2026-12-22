# A grant on one page that its child pages inherit: to a member at a level
# (view or edit), or by public link. A member share counts only on a
# restricted page; a public link shows its page and what is under it, read
# only, to anyone holding it. A view link (#103) is a public link with a
# view: it shows that view of its table and nothing else (Access), and goes
# when the view is deleted. A page has one live link of its own and each of
# its views one. Only a SHA-256 digest of a link's token is stored, so a
# link is shown once, when it is made. Changes go through Sharing.
class Share < ApplicationRecord
  LEVELS = %w[view edit].freeze

  belongs_to :page
  belongs_to :member, optional: true
  belongs_to :created_by, class_name: "Member"
  belongs_to :view, optional: true

  # What a view link was made from (View#link_guard), as its maker made it
  # or a member last saved the view.
  attribute :view_guard, :json

  attr_reader :token

  validates :level, inclusion: { in: LEVELS }, if: :member_id
  validates :level, absence: true, unless: :member_id
  validates :token_digest, presence: true, unless: :member_id
  validates :token_digest, absence: true, if: :member_id
  validates :view_id, absence: true, if: :member_id
  validate :view_of_page, if: :view_id

  scope :for_members, -> { where.not(member_id: nil) }
  scope :links, -> { where(member_id: nil) }
  scope :page_links, -> { links.where(view_id: nil) }
  scope :view_links, -> { links.where.not(view_id: nil) }
  scope :switched_on, -> { where(revoked_at: nil) }

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

  # The public link this token opens, if it is switched on.
  def self.find_link(token)
    links.switched_on.find_by(token_digest: digest(token)) if token.present?
  end

  # A new public link for page, or for one view of it (a table); its token
  # is readable once, on this instance.
  def self.new_link(page:, created_by:, view: nil)
    token = SecureRandom.urlsafe_base64(32)
    new(page: page, view: view, created_by: created_by, token_digest: digest(token)).tap { it.instance_variable_set(:@token, token) }
  end

  # The keys of the fields a view link shows; it never shows another. None
  # for a guard of any other shape.
  def guarded_fields = guard_list("fields")

  # The tables a view link's guard was read from.
  def guarded_tables = guard_list("tables")

  def link? = member_id.nil?
  def view_link? = link? && view_id.present?
  def edit? = level == "edit"

  private
    def guard_list(name)
      list = view_guard[name] if view_guard.is_a?(Hash)
      list.is_a?(Array) ? list.map(&:to_s) : []
    end

    def view_of_page
      errors.add(:view, "belongs to another table") unless view && view.table_id == page_id
    end
end

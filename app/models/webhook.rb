# Where datum sends row events (M11): a URL, a secret (made by datum,
# shown once, kept encrypted to sign with), the tables it listens to (all,
# or a list), the events (row.created, row.updated, row.deleted), and
# whether it may reach private addresses (off by default; see
# Webhooks::Address). Owners and editors add and change webhooks (#54); only
# an owner may allow private addresses.
#
# Each matching row write queues a Delivery in the write's own transaction
# (Webhooks::Queue). A webhook whose deliveries have failed for FAILING_FOR
# is switched off, and says so, until an owner switches it on again.
class Webhook < ApplicationRecord
  EVENTS = %w[row.created row.updated row.deleted].freeze
  SIGNING_FORMATS = Webhooks::Secrets::FORMATS
  FAILING_FOR = 1.day
  SENDS_PER_MINUTE = 60 # deliveries sent to one webhook in a minute; the rest wait
  NO_TABLES = "Switched off: every table this webhook listened to was deleted. Add a new webhook.".freeze
  DRAIN_LEASE = 10.minutes # a drain job not heard from this long ended with its process

  belongs_to :created_by, class_name: "Member"
  has_many :deliveries, dependent: :delete_all

  attribute :table_ids, :json
  attribute :events, :json, default: -> { EVENTS.dup }

  attr_reader :secret

  validates :events, presence: { message: "needs at least one event" }
  validates :signing_format, inclusion: { in: SIGNING_FORMATS, message: "must be datum or standard" }
  validate :events_known
  # Asked only of tables being chosen: one deleted since must not stop the
  # webhook from being switched off or failing.
  validate :tables_known, if: -> { new_record? || will_save_change_to_table_ids? }
  validate :private_by_owner, if: -> { allow_private && (new_record? || will_save_change_to_allow_private?) }
  validate :url_usable, if: -> { new_record? || will_save_change_to_url? || will_save_change_to_allow_private? }

  before_validation(on: :create) { self.secret = Webhooks::Secrets.generate(format: signing_format) if secret_ciphertext.blank? }

  scope :switched_on, -> { where(disabled_at: nil) }

  # The webhooks that hear event on table, switched on.
  def self.listening(table, event)
    switched_on.select { it.events.include?(event) && (it.table_ids.nil? || it.table_ids.include?(table.id)) }
  end

  def secret=(text)
    @secret = text
    self.secret_ciphertext = Webhooks::Secrets.encrypt(text)
  end

  def signing_secret = @secret || Webhooks::Secrets.decrypt(secret_ciphertext)

  # A new secret, shown once; deliveries from now on are signed with it.
  def regenerate_secret!
    self.secret = Webhooks::Secrets.generate(format: signing_format)
    save!
    secret
  end

  def standard_webhooks? = signing_format == "standard"

  def switched_on? = disabled_at.nil?

  # Owners change any webhook; editors, any but one that may reach private
  # addresses, which is an owner's choice.
  def changeable_by?(member) = allow_private ? member.owner? : member.editor?

  def switch_off!(reason)
    transaction do
      update!(disabled_at: Time.current, disabled_reason: reason)
      deliveries.where(state: %w[pending sending]).update_all(state: "stopped", next_attempt_at: nil, updated_at: Time.current)
    end
  end

  # A table is deleted for good: no webhook names it any more. One that named
  # only that table keeps an empty list (never nil, which is every table) and
  # is switched off.
  def self.table_deleted(table)
    where.not(table_ids: nil).select { it.table_ids.include?(table.id) }.each do |webhook|
      webhook.update_columns(table_ids: webhook.table_ids - [ table.id ], updated_at: Time.current)
      webhook.switch_off!(NO_TABLES) if webhook.tables_gone? && webhook.switched_on?
    end
  end

  # Whether every table it listened to has been deleted for good.
  def tables_gone? = table_ids == []

  # False, with nothing changed, for a webhook with no table left to hear.
  def switch_on!
    return false if tables_gone?

    update!(disabled_at: nil, disabled_reason: nil, failing_since: nil)
    drain_later
    true
  end

  # Starts the one job that sends this webhook's deliveries, in order, at
  # its rate (DeliverWebhooksJob), unless one is queued or running already
  # (it holds drain_queued_at and picks up deliveries queued meanwhile). So
  # a paste of 5,000 rows queues one job for the webhook, not 5,000.
  def drain_later
    taken = self.class.where(id: id).where("drain_queued_at IS NULL OR drain_queued_at < ?", DRAIN_LEASE.ago)
      .update_all(drain_queued_at: Time.current) == 1
    DeliverWebhooksJob.perform_later(webhook_id: id, leased: true) if taken
    taken
  end

  # After a delivery fails: once failing for FAILING_FOR, switched off.
  def failed!(error)
    update_columns(failing_since: Time.current) if failing_since.nil?
    return unless failing_since <= FAILING_FOR.ago && switched_on?

    switch_off!("Switched off #{Clock.stamp(Time.current)}: every delivery failed for a day. The last: #{error}".truncate(250))
  end

  def succeeded! = (update_columns(failing_since: nil) if failing_since)

  # The next of its deliveries that is due, oldest first.
  def next_due = deliveries.due.order(:id).first

  # Whether this webhook may send now, or has sent SENDS_PER_MINUTE this minute.
  def within_rate? = DeliveryAttempt.where(webhook_id: id, created_at: 1.minute.ago..).count < SENDS_PER_MINUTE

  def tables = table_ids.nil? ? nil : Page.where(id: table_ids, kind: "table").order(:title).to_a

  private
    def events_known
      unknown = Array(events) - EVENTS
      errors.add(:events, "can only be #{EVENTS.to_sentence(last_word_connector: " or ")}") if unknown.any? || !events.is_a?(Array)
    end

    def tables_known
      return if table_ids.nil?
      return errors.add(:base, "Choose at least one table, or every table") unless table_ids.is_a?(Array) && table_ids.any? && table_ids.all?(Integer)

      tables = Page.where(id: table_ids, kind: "table").to_a
      # A table its maker may not view reads as no table at all: the answer
      # never says which ids are tables they cannot see.
      tables = tables.select { Access.new(created_by).allow?(:view, it) } if created_by
      errors.add(:base, "One of the tables chosen is not a table") if tables.size != table_ids.uniq.size
    end

    def private_by_owner
      errors.add(:base, "Only an owner can let a webhook reach a private address") unless created_by&.owner?
    end

    def url_usable
      Webhooks::Address.check(url, allow_private: allow_private)
    rescue Webhooks::Address::Refused => refused
      errors.add(:base, refused.message.delete_suffix("."))
    end
end

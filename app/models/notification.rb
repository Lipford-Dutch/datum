# Something a member is told about, in the app: they were mentioned, someone
# commented on a page they commented on or created, a person field was set
# to them, or a rule sent them a message. Created only through Notifier;
# read through Notifications::Inbox, which shows only what the member may
# still see. Removed after KEEP_FOR by NotificationsCleanupJob.
class Notification < ApplicationRecord
  KINDS = %w[mention comment person rule].freeze
  KEEP_FOR = 90.days

  belongs_to :member
  belongs_to :page
  belongs_to :actor, class_name: "Member", optional: true
  belongs_to :comment, optional: true
  belongs_to :change, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :message, length: { maximum: 500 }

  scope :unread, -> { where(read_at: nil) }
  scope :expired, -> { where(created_at: ...KEEP_FOR.ago) }

  def read? = read_at.present?
  def unread? = !read?

  # The member's own stream (the one their sidebar already hears), on which
  # the bell is told to reload.
  def self.stream_for(member) = Page::Broadcasts.stream_for(member)

  BELL = "notification_bell".freeze

  # Removes the expired ones, each on its own, so one that fails is logged
  # and the rest still go. Returns how many failed.
  def self.remove_expired
    expired.find_each.count do |notification|
      notification.delete
      false
    rescue StandardError => error
      Rails.logger.error("Could not remove notification #{notification.id}: #{error.class}: #{error.message}")
      true
    end
  end
end

# A signed-in browser. It ends after IDLE_LIMIT without use, or at once when
# its member is deactivated.
class Session < ApplicationRecord
  IDLE_LIMIT = 30.days
  TOUCH_EVERY = 1.hour

  belongs_to :member

  before_validation(on: :create) { self.last_active_at ||= Time.current }

  scope :fresh, -> { where(last_active_at: IDLE_LIMIT.ago..) }
  scope :expired, -> { where(last_active_at: ...IDLE_LIMIT.ago) } # removed daily (RemoveOldSessionsJob)

  # The session with this id if it is still in use and its member active.
  def self.resume(id)
    fresh.joins(:member).merge(Member.active.people).find_by(id: id) if id
  end

  # Records use at most once per TOUCH_EVERY. True when it did.
  def mark_active
    return false if last_active_at > TOUCH_EVERY.ago

    DiskFull.tolerate(returning: false) { update_column(:last_active_at, Time.current) } # M15: a read goes on when the disk is full
  end
end
